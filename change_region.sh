#!/bin/sh
# LG webOS TV region change / customized distribution
# Based on: https://github.com/lennylxx/lg-geolock-bypass
# Original author: lennylxx (2026). Modifications: 3642 -> UKR,
# direct luna-send for country settings, and argument validation.
#
# MIT License
# Copyright (c) 2026 lennylxx
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#
# WARNING: Writing NVRAM has real risk. Record the original Area Option first.
# For 3642: Area Option refers to the CS group; user-facing service country UKR
# is selected separately. Broadcast Country may be a different setting.
# LG Settings may reset country selection after reboot; always verify.
# Changes (v1.1): all Settings Service read/write uses the luna-send CLI.
# NVRAM and configd retain their working palmbus mechanisms.

NODE_PATH=/usr/lib/node_modules:/usr/lib/nodejs
export NODE_PATH

# Provide the in-memory pmloglib stub used by the original palmbus approach.
NODE_BOOTSTRAP='
var Module=require("module"),originalLoad=Module._load;
function noop(){}
function logger(){return{log:noop,info:noop,warning:noop,error:noop};}
var pmloglib={log:noop,info:noop,warning:noop,error:noop,Console:logger,Context:logger};
Module._load=function(request,parent,isMain){
  if(request==="pmloglib")return pmloglib;
  return originalLoad.apply(this,arguments);
};
function createHandle(pb){
  try{return new pb.Handle("");}
  catch(singleArgumentError){
    try{return new pb.Handle("",true);}
    catch(twoArgumentError){
      throw new Error("Unable to create palmbus Handle: "+singleArgumentError.message+"; "+twoArgumentError.message);
    }
  }
}'

read_area() {
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.lowlevelstorage/getData",
  JSON.stringify({dbgroups:[{dbid:"factory",items:["contiArea2All"]}]}))
.on("response",function(m){
  var r=JSON.parse(m.payload());
  if(!r.returnValue){console.error("[-] Read failed: "+m.payload());process.exit(1);return;}
  var v=parseInt(r.dbgroups[0].items.contiArea2All,10);
  console.log("Current area option: "+v);
  console.log("  continentIdx:     "+(v&0x7F));
  console.log("  languageCountry:  "+((v>>7)&0x1F));
  console.log("  hwSettingGroup:   "+((v>>12)&0xF));
  process.exit(0);
});
setTimeout(function(){console.error("[-] Read timed out");process.exit(1);},5000);'
}

write_area() {
  AREA="$1"
  node -e "$NODE_BOOTSTRAP"'
var area="'"$AREA"'";
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.lowlevelstorage/setData",
  JSON.stringify({dbgroups:[{dbid:"factory",items:{contiArea2All:area}}]}))
.on("response",function(m){
  var r=JSON.parse(m.payload());
  if(!r.returnValue){console.error("[-] NVRAM write failed: "+m.payload());process.exit(1);return;}
  console.log("[+] NVRAM contiArea2All set to "+area);
  setTimeout(function(){
    h.call("luna://com.webos.service.lowlevelstorage/getData",
      JSON.stringify({dbgroups:[{dbid:"factory",items:["contiArea2All"]}]}))
    .on("response",function(rm){
      var rr=JSON.parse(rm.payload());
      console.log("[+] Verify: "+rm.payload());
      var got=rr.returnValue&&rr.dbgroups&&rr.dbgroups[0]&&rr.dbgroups[0].items.contiArea2All;
      process.exit(String(got)===String(area)?0:1);
    });
  },1000);
});
setTimeout(function(){console.error("[-] NVRAM operation timed out");process.exit(1);},7000);'
}

# Keep the NVRAM and configd access via palmbus.  Settings Service access
# deliberately uses luna-send, which has been tested on the target TV.
set_config_values() {
  LC_NAME="$1"
  HW_NAME="$2"
  CONTINENT_IDX="$3"
  node -e "$NODE_BOOTSTRAP"'
var lc=process.argv[1],hw=process.argv[2],ci=parseInt(process.argv[3],10);
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.config/setConfigs",
  JSON.stringify({configs:{"tv.model.languageCountrySel":lc,"tv.model.hwSettingGroup":hw,"tv.model.continentIndx":ci}}))
.on("response",function(m){
  console.log("[+] configd: "+m.payload());
  try { var r=JSON.parse(m.payload());process.exit(r.returnValue?0:1); }
  catch(e) { console.error("[-] Invalid configd reply: "+e.message);process.exit(1); }
});
setTimeout(function(){console.error("[-] configd timed out");process.exit(1);},6000);' \
    "$LC_NAME" "$HW_NAME" "$CONTINENT_IDX"
}

# Use the exact Settings Service URI tested via luna-send on LG webOS.
SETTINGS_URI='luna://com.webos.settingsservice'

read_country_settings() {
  if ! command -v luna-send >/dev/null 2>&1; then
    echo '[-] luna-send is not available on this TV.' >&2
    return 1
  fi
  SETTINGS_READ="$(luna-send -n 1 -f \
    "$SETTINGS_URI/getSystemSettings" \
    '{"category":"option","keys":["country","smartServiceCountryCode3","localeCountryGroup"]}' 2>&1)"
  READ_RC=$?
  printf 'settings:       %s\n' "$SETTINGS_READ"
  if [ "$READ_RC" -ne 0 ] || ! printf '%s\n' "$SETTINGS_READ" | grep -Eq '"returnValue"[[:space:]]*:[[:space:]]*true'; then
    echo '[-] Could not read country settings through luna-send.' >&2
    return 1
  fi
  return 0
}

# Directly set the country and read it back; do NOT modify NVRAM here.
set_service_country() {
  CC="$1"
  LANG_GROUP="$2"
  if ! command -v luna-send >/dev/null 2>&1; then
    echo '[-] luna-send is not available; refusing to claim a settings update.' >&2
    return 1
  fi
  # CC and LANG_GROUP are generated from the script's fixed country mappings.
  SETTINGS_PAYLOAD="$(printf \
    '{"category":"option","settings":{"country":"%s","smartServiceCountryCode3":"%s","localeCountryGroup":"%s"}}' \
    "$CC" "$CC" "$LANG_GROUP")"
  SETTINGS_WRITE="$(luna-send -n 1 -f \
    "$SETTINGS_URI/setSystemSettings" "$SETTINGS_PAYLOAD" 2>&1)"
  WRITE_RC=$?
  printf '[+] settings write: %s\n' "$SETTINGS_WRITE"
  if [ "$WRITE_RC" -ne 0 ] || ! printf '%s\n' "$SETTINGS_WRITE" | grep -Eq '"returnValue"[[:space:]]*:[[:space:]]*true'; then
    echo '[-] setSystemSettings failed; NVRAM has NOT been rolled back.' >&2
    return 1
  fi
  if ! read_country_settings; then
    echo '[-] Settings write acknowledged, but read-back failed.' >&2
    return 1
  fi
  # Check all three keys.  A successful API reply is not enough on its own.
  for KEY in country smartServiceCountryCode3; do
    if ! printf '%s\n' "$SETTINGS_READ" | grep -Eq '"'"$KEY"'"[[:space:]]*:[[:space:]]*"'"$CC"'"'; then
      echo "[-] Read-back mismatch for $KEY (expected $CC)." >&2
      return 1
    fi
  done
  if ! printf '%s\n' "$SETTINGS_READ" | grep -Eq '"localeCountryGroup"[[:space:]]*:[[:space:]]*"'"$LANG_GROUP"'"'; then
    echo "[-] Read-back mismatch for localeCountryGroup (expected $LANG_GROUP)." >&2
    return 1
  fi
  echo "[+] Verified service country $CC / $LANG_GROUP via luna-send."
  return 0
}

# Preserve the original US special case.
set_configd_us() {
  set_config_values US US 10 || return 1
  set_service_country USA langSelUS
}

# The original area-code mappings are best-effort; 3642 explicitly maps to UKR.
set_configd() {
  AREA="$1"
  REGION_META="$(node -e '
var area=parseInt(process.argv[1],10);
var LC=["NORDIC","NON NORDIC","EAST EU","WEST EU","ETC EU","AJ","JA","IL","TW","CO","PA","CN","HK","KR","US","CA","MX","HN","BR","CL","PE","AR","EC","JP","EU","IR","PH","BW","CS"];
var HW=["EU","AJ JA IL","TW CO","CN HK","KR","US","SA","JP"];
var COUNTRY={US:"USA",CA:"CAN",MX:"MEX",BR:"BRA",AR:"ARG",CL:"CHL",PE:"PER",CO:"COL",EC:"ECU",HN:"HND",PA:"PAN",CN:"CHN",HK:"HKG",TW:"TWN",KR:"KOR",JP:"JPN",PH:"PHL",IL:"ISR",EU:"DEU",AJ:"AUS",JA:"ZAF",CS:"RUS"};
var LANGGRP={US:"langSelUS",CA:"langSelUS",MX:"langSelUS",BR:"langSelBR",CN:"langSelCN",HK:"langSelHK",TW:"langSelTW",KR:"langSelKR",JP:"langSelJP",EU:"langSelEU"};
var ci=area&0x7F,lc=(area>>7)&0x1F,hw=(area>>12)&0xF;
var lcName=LC[lc]||"US",hwName=HW[hw]||"US";
var cc=(area===3642)?"UKR":(COUNTRY[lcName]||lcName);
var lg=(area===3642)?"langSelCS":(LANGGRP[lcName]||"langSel"+lcName);
console.log([ci,lcName,hwName,cc,lg].join("|"));
' "$AREA")" || return 1
  IFS='|' read -r CI LC_NAME HW_NAME CC LANG_GROUP <<EOF
$REGION_META
EOF
  if [ -z "$CI" ] || [ -z "$LC_NAME" ] || [ -z "$HW_NAME" ] || [ -z "$CC" ] || [ -z "$LANG_GROUP" ]; then
    echo '[-] Area-code mapping failed.' >&2
    return 1
  fi
  echo "[+] Decoded: ci=$CI lang=$LC_NAME hw=$HW_NAME country=$CC"
  set_config_values "$LC_NAME" "$HW_NAME" "$CI" || return 1
  set_service_country "$CC" "$LANG_GROUP"
}

set_country_ukr() {
  set_service_country UKR langSelCS
}

reboot_tv() {
  echo 'Rebooting TV (NOT factory reset)...'
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.sleep/shutdown/machineReboot",
  JSON.stringify({reason:"remoteKey"}));
setTimeout(function(){process.exit(0);},3000);'
}

# Verify NVRAM/factorymanager/configd via the existing working palmbus code.
# Verify country settings separately via luna-send so we get the correct LS2
# permissions even when palmbus.Handle gets "Access denied".
verify_core() {
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
function request(uri,params,label,callback){
  h.call(uri,JSON.stringify(params)).on("response",function(m){
    console.log(label+m.payload());
    try { callback(JSON.parse(m.payload())); }
    catch(e) { console.error("[-] Invalid response for "+label+": "+e.message);process.exit(1); }
  });
}
request("luna://com.webos.service.lowlevelstorage/getData",
  {dbgroups:[{dbid:"factory",items:["contiArea2All"]}]},"NVRAM:          ",function(nv){
  if(!nv.returnValue){process.exit(1);return;}
  var area=String(nv.dbgroups[0].items.contiArea2All);
  request("luna://com.webos.service.factorymanager/getFactoryOpt",
    {keys:["contiArea2All"],subscribe:false},"factorymanager: ",function(fm){
    if(fm.returnValue && String(fm.contiArea2All)!==area){
      console.error("[!] WARNING: factorymanager differs from NVRAM; may need a normal reboot.");
    }
    request("luna://com.webos.service.config/getConfigs",
      {configNames:["tv.model.languageCountrySel","tv.model.hwSettingGroup","tv.model.continentIndx"]},
      "configd:        ",function(cf){ process.exit(cf.returnValue?0:1); });
  });
});
setTimeout(function(){console.error("[-] Verify core timed out");process.exit(1);},8000);'
}

verify() {
  verify_core || return 1
  read_country_settings
}

usage() {
  cat <<'HELP'
Usage: change_region.sh <read|verify|3642|country-ukr|reboot|AREA_CODE>
  read          Read current NVRAM area code (no changes)
  verify        Read NVRAM, factorymanager, configd and country via luna-send
  3642          Set Area Option CS/EU and attempt UKR service country
  country-ukr   Set and verify UKR service country; DO NOT rewrite NVRAM
  reboot        Normal reboot (NOT factory reset)
  AREA_CODE     Set another decimal area code (risk: check compatibility)
HELP
}

case "${1:-}" in
  read) read_area ;;
  verify) verify ;;
  reboot) reboot_tv ;;
  country-ukr) set_country_ukr ;;
  ''|help|-h|--help) usage ;;
  *[!0-9]*) echo "[-] Unknown command/invalid area code: $1" >&2; usage; exit 2 ;;
  *)
    if [ "$1" -lt 1 ] || [ "$1" -gt 65535 ]; then
      echo '[-] Area code must be a decimal integer from 1 to 65535.' >&2
      exit 2
    fi
    echo "Setting area option to $1 ..."
    write_area "$1" || exit $?
    echo 'Updating configd and service-country settings...'
    if [ "$1" = '22282' ]; then
      set_configd_us || exit $?
    else
      set_configd "$1" || exit $?
    fi
    echo 'Done. Verify before and after a normal reboot; never factory reset as a routine step.'
    ;;
esac
