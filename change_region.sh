#!/bin/sh
# LG webOS TV region change / customized distribution
# Based on: https://github.com/lennylxx/lg-geolock-bypass
# Original author: lennylxx (2026). Modifications: 3642 -> UKR,
# com.webos.settingsservice for settings read/write, and argument validation.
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

# Keep the original special-case US mapping; use the working settings service.
set_configd_us() {
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.config/setConfigs",
  JSON.stringify({configs:{"tv.model.languageCountrySel":"US","tv.model.hwSettingGroup":"US","tv.model.continentIndx":10}}))
.on("response",function(m){console.log("[+] configd: "+m.payload());});
setTimeout(function(){
  h.call("luna://com.webos.settingsservice/setSystemSettings",
    JSON.stringify({category:"option",settings:{country:"USA",smartServiceCountryCode3:"USA",localeCountryGroup:"langSelUS"}}))
  .on("response",function(m){
    console.log("[+] settings: "+m.payload());
    var r=JSON.parse(m.payload());process.exit(r.returnValue?0:1);
  });
},500);
setTimeout(function(){console.error("[-] Settings timed out");process.exit(1);},5000);'
}

# Mappings other than US are best-effort; 3642 -> UKR is explicit.
set_configd() {
  AREA="$1"
  node -e "$NODE_BOOTSTRAP"'
var area=parseInt("'"$AREA"'",10);
var LC=["NORDIC","NON NORDIC","EAST EU","WEST EU","ETC EU","AJ","JA","IL","TW","CO","PA","CN","HK","KR","US","CA","MX","HN","BR","CL","PE","AR","EC","JP","EU","IR","PH","BW","CS"];
var HW=["EU","AJ JA IL","TW CO","CN HK","KR","US","SA","JP"];
var COUNTRY={US:"USA",CA:"CAN",MX:"MEX",BR:"BRA",AR:"ARG",CL:"CHL",PE:"PER",CO:"COL",EC:"ECU",HN:"HND",PA:"PAN",CN:"CHN",HK:"HKG",TW:"TWN",KR:"KOR",JP:"JPN",PH:"PHL",IL:"ISR",EU:"DEU",AJ:"AUS",JA:"ZAF",CS:"RUS"};
var LANGGRP={US:"langSelUS",CA:"langSelUS",MX:"langSelUS",BR:"langSelBR",CN:"langSelCN",HK:"langSelHK",TW:"langSelTW",KR:"langSelKR",JP:"langSelJP",EU:"langSelEU"};
var ci=area&0x7F,lc=(area>>7)&0x1F,hw=(area>>12)&0xF;
var lcName=LC[lc]||"US",hwName=HW[hw]||"US";
var cc=(area===3642)?"UKR":(COUNTRY[lcName]||lcName);
var lg=(area===3642)?"langSelCS":(LANGGRP[lcName]||"langSel"+lcName);
console.log("[+] Decoded: ci="+ci+" lang="+lcName+" hw="+hwName+" country="+cc);
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.config/setConfigs",
  JSON.stringify({configs:{"tv.model.languageCountrySel":lcName,"tv.model.hwSettingGroup":hwName,"tv.model.continentIndx":ci}}))
.on("response",function(m){console.log("[+] configd: "+m.payload());});
setTimeout(function(){
  h.call("luna://com.webos.settingsservice/setSystemSettings",
    JSON.stringify({category:"option",settings:{country:cc,smartServiceCountryCode3:cc,localeCountryGroup:lg}}))
  .on("response",function(m){
    console.log("[+] settings: "+m.payload());
    var r=JSON.parse(m.payload());process.exit(r.returnValue?0:1);
  });
},500);
setTimeout(function(){console.error("[-] Settings timed out");process.exit(1);},5000);'
}

# Set just the user-facing service country; does NOT rewrite Area Option.
set_country_ukr() {
  # This luna-send endpoint was verified on the LG webOS 26 TV in the field.
  # Fall back to the original palmbus approach where luna-send is unavailable.
  if command -v luna-send >/dev/null 2>&1; then
    RESPONSE="$(luna-send -n 1 -f \
      luna://com.webos.settingsservice/setSystemSettings \
      '{"category":"option","settings":{"country":"UKR","smartServiceCountryCode3":"UKR","localeCountryGroup":"langSelCS"}}')" || return 1
    printf '%s\n' "$RESPONSE"
    printf '%s\n' "$RESPONSE" | grep -Eq '"returnValue"[[:space:]]*:[[:space:]]*true'
    return $?
  fi
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.settingsservice/setSystemSettings",
  JSON.stringify({category:"option",settings:{country:"UKR",smartServiceCountryCode3:"UKR",localeCountryGroup:"langSelCS"}}))
.on("response",function(m){
  console.log("[+] settings: "+m.payload());
  var r=JSON.parse(m.payload());process.exit(r.returnValue?0:1);
});
setTimeout(function(){console.error("[-] Settings timed out");process.exit(1);},5000);'
}

reboot_tv() {
  echo 'Rebooting TV (NOT factory reset)...'
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.sleep/shutdown/machineReboot",
  JSON.stringify({reason:"remoteKey"}));
setTimeout(function(){process.exit(0);},3000);'
}

verify() {
  node -e "$NODE_BOOTSTRAP"'
var pb=require("palmbus"),h=createHandle(pb);
h.call("luna://com.webos.service.lowlevelstorage/getData",
  JSON.stringify({dbgroups:[{dbid:"factory",items:["contiArea2All"]}]}))
.on("response",function(m){console.log("NVRAM:          "+m.payload());});
setTimeout(function(){
  h.call("luna://com.webos.service.factorymanager/getFactoryOpt",
    JSON.stringify({keys:["contiArea2All"],subscribe:false}))
  .on("response",function(m){console.log("factorymanager: "+m.payload());});
},500);
setTimeout(function(){
  h.call("luna://com.webos.service.config/getConfigs",
    JSON.stringify({configNames:["tv.model.languageCountrySel","tv.model.hwSettingGroup","tv.model.continentIndx"]}))
  .on("response",function(m){console.log("configd:        "+m.payload());});
},1000);
setTimeout(function(){
  h.call("luna://com.webos.settingsservice/getSystemSettings",
    JSON.stringify({category:"option",keys:["country","smartServiceCountryCode3","localeCountryGroup"]}))
  .on("response",function(m){
    console.log("settings:       "+m.payload());
    var r=JSON.parse(m.payload());process.exit(r.returnValue?0:1);
  });
},1500);
setTimeout(function(){console.error("[-] Verify timed out");process.exit(1);},6000);'
}

usage() {
  cat <<'HELP'
Usage: change_region.sh <read|verify|3642|country-ukr|reboot|AREA_CODE>
  read          Read current NVRAM area code (no changes)
  verify        Read NVRAM, factorymanager, configd and service-country settings
  3642          Set Area Option CS/EU and attempt UKR service country
  country-ukr   Set UKR service country only; DO NOT rewrite NVRAM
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
      if [ "$1" = '3642' ]; then
        echo 'Confirming Ukraine service country via luna-send/LS2...'
        set_country_ukr || { echo '[-] UKR settings confirmation failed; verify manually.' >&2; exit 1; }
      fi
    fi
    echo 'Done. Verify before and after a normal reboot; never factory reset as a routine step.'
    ;;
esac
