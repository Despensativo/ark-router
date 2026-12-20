// ark-rrmd-11k.uc - 802.11k Table E-4 Collector (lazy-loaded; 0 B RAM when OFF)
let ty=type,len=length,pu=push,N=null,T=!0,F=!1,H="hostapd.",OB="object",AY="array",SR="string",FN="function",
BC="ff:ff:ff:ff:ff:ff",ZM="00:00:00:00:00:00",MC=64,TTL=600,MT=4,MP=1,ish=s=>ty(s)==SR&&substr(s,0,8)==H,
rnd=x=>x>=0?int(x+0.5):-int(-x+0.5),r1=x=>rnd(x*10)/10.0,
tf=(v,d)=>{let t=ty(v),s;return t=="int"||t=="double"?+v:t==SR&&(s=trim(v))&&match(s,/^-?[0-9]+(\.[0-9]+)?$/)?+s:(d??0.0);},
ti=(v,d)=>int(tf(v,d??0)),vmac=s=>ty(s)==SR&&!!match(s,/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/),vif=s=>ty(s)==SR&&!!match(s,/^[A-Za-z0-9._-]+$/);

function op_class(b,ch){
 let c=ti(ch,0);
 if(b=="2g")return c>=1&&c<=13?81:c==14?82:N;
 if(b=="5g")return c>=36&&c<=48?115:c>=52&&c<=64?118:c>=100&&c<=144?121:c>=149&&c<=161?124:c>=165&&c<=177?125:N;
 return b=="6g"&&c>=1&&c<=233?131:N;
}

function freq_info(fq){
 let f=ti(fq,0);if(f<2400)return N;
 let b=f<3000?"2g":f>=5925?"6g":"5g",
     ch=b=="2g"?(f==2484?14:int((f-2407)/5)):b=="6g"?int((f-5950)/5):int((f-5000)/5),oc=op_class(b,ch);
 return oc?{band:b,ch:ch,op_class:oc}:N;
}

function select_mode(sta,mbps){
 if(ty(sta)!=OB||ty(sta.rrm)!=AY||len(sta.rrm)<1)return N;
 let r0=ti(sta.rrm[0],0);
 if((r0&0x50)==0)return N;
 if((r0&0x40)!=0)return{mode:2,duration:10,cooldown:60};
 return (r0&0x10)!=0&&tf(mbps,0.0)<2.0?{mode:0,duration:50,cooldown:300}:N;
}

function parse_report(d,now){
 if(ty(d)!=OB||(d["rep-mode"]!=N&&ti(d["rep-mode"],0)!=0))return N;
 let sta=vmac(d.address)?lc(d.address):N,bssid=vmac(d.bssid)?lc(d.bssid):N;
 if(!sta||!bssid||bssid==ZM||d.rcpi==N)return N;
 let rc=ti(d.rcpi,-1),rs=d.rsni==N?N:ti(d.rsni,255),dbm=N,snr=N;
 // Apple iOS/macOS quirk: raw signed 8-bit RSSI (-90..-15 dBm => 166..241) with rsni==0
 if(rs===0&&rc>=166&&rc<=241)dbm=r1(rc-256.0);
 else{
  if(rc<=0||rc==255||rc>220)return N;
  dbm=r1((rc/2.0)-110.0);
  if(dbm>-15.0||dbm<-105.0)return N;
  snr=rs==N||rs==255||rs==0?N:r1((rs/2.0)-10.0);
 }
 return{sta:sta,bssid:bssid,op_class:ti(d["op-class"],0),channel:ti(d.channel,0),rssi_dbm:dbm,snr_db:snr,ts:ti(now,time())};
}

let bub=N,sub=N,subs={},caps={},bme={},cache={},scd={},rr_i=0,nref=time;

function prune(now){
 let nw=ti(now,nref()),ks=[];
 for(let k,e in cache){if(!e||(nw-e.ts)>TTL)delete cache[k];else pu(ks,k);}
 if(len(ks)>MC){
  ks=sort(ks,(a,b)=>cache[a].ts<cache[b].ts?-1:cache[a].ts>cache[b].ts?1:0);
  for(let i=0;i<len(ks)-MC;i++)delete cache[ks[i]];
 }
 for(let m,t in scd)if(nw-t>TTL)delete scd[m];
}

function ingest(d,now){let e=parse_report(d,now);if(!e)return N;cache[e.sta+"|"+e.bssid]=e;prune(e.ts);return e;}

function summary(now,en){
 prune(ti(now,nref()));let out=[];for(let k,e in cache)pu(out,e);
 return{enabled:en!==F,count:len(out),entries:sort(out,(a,b)=>a.ts>b.ts?-1:a.ts<b.ts?1:0)};
}

function probe_caps(ub,i){
 if(caps[i]!=N)return caps[i];
 let r={req:F,rd:F,bme:F};
 try{
  let s=ub.list(H+i),o=ty(s)==AY&&len(s)?s[0]:ty(s)==OB?(s[H+i]||s):N;
  if(ty(o)==OB){let q=o.rrm_beacon_req;r.req=q!=N;r.rd=ty(q)==OB&&q.reporting_detail!=N;r.bme=o.bss_mgmt_enable!=N;caps[i]=r;}
 }catch(e){}
 return r;
}

function stop(){
 if(sub){
  if(ty(sub.remove)==FN)try{sub.remove();}catch(e){}
  else if(ty(sub.unsubscribe)==FN)for(let i in subs)try{sub.unsubscribe(H+i);}catch(e){}
 }
 sub=N;bub=N;subs={};caps={};bme={};cache={};scd={};rr_i=0;
}

function ensure_sub(ub,ifns,uup){
 if(!ub||ty(ub.subscriber)!=FN)return F;
 if(ub!==bub){if(sub&&ty(sub.remove)==FN)try{sub.remove();}catch(e){}sub=N;subs={};caps={};bme={};bub=ub;}
 if(!sub){
  sub=ub.subscriber(
   req=>{if(req&&req.type=="beacon-report"&&ty(req.data)==OB)ingest(req.data,nref());return 0;},
   id=>{subs={};caps={};bme={};}
  );
  if(!sub)return F;
 }
 let w={};for(let i in ifns)if(vif(i))w[i]=1;
 for(let i in subs)if(!w[i]){try{if(ty(subs[i].unsubscribe)==FN)subs[i].unsubscribe(H+i);else if(ty(sub.unsubscribe)==FN)sub.unsubscribe(H+i);}catch(e){}delete subs[i];delete caps[i];delete bme[i];}
 for(let i in w){
  let cp=probe_caps(ub,i);if(!cp.req)continue;
  if(!subs[i])try{if(sub.subscribe(H+i))subs[i]=sub;}catch(e){}
  if(!uup&&cp.bme&&!bme[i])try{ub.call(H+i,"bss_mgmt_enable",{beacon_report:T});bme[i]=T;}catch(e){}
 }
 return T;
}

let bss_fi=o=>o.freq?freq_info(o.freq):o.band&&o.channel?{band:o.band,ch:ti(o.channel),op_class:op_class(o.band,o.channel)}:N;

function tick(ctx){
 let nw=ti(ctx&&ctx.now,time());nref=()=>nw;
 if(!ctx||ctx.is_qsdk)return{sent:0,requests:[],reason:"qsdk_unsupported",summary:{enabled:F,count:0,entries:[]}};
 let ub=ctx.ub;if(!ub||ty(ub.subscriber)!=FN)return{sent:0,requests:[],reason:"ubus_subscriber_unavailable",summary:summary(nw,F)};
 let mb=tf(ctx.mbps,0.0),li=ty(ctx.local_info)==OB?ctx.local_info:{},ri=ty(ctx.remote_info)==OB?ctx.remote_info:{},
     uup=ctx.usteer_up!=N?!!ctx.usteer_up:len(keys(li))>0,bl=[],ifns=[];
 if(len(keys(li))>0){
  for(let k,v in li)if(ish(k)&&ty(v)==OB){
   let i=substr(k,8);if(vif(i)){pu(ifns,i);pu(bl,{ifname:i,ssid:v.ssid||"",freq:ti(v.freq),channel:ti(v.channel),band:v.band||""});}
  }
 }else{
  let os=[];try{os=ub.list()||[];}catch(e){}
  if(ty(os)==AY)for(let o in os){
   if(o=="usteer")uup=T;
   if(ish(o)){
    let i=substr(o,8),st=N;if(!vif(i))continue;pu(ifns,i);
    try{st=ub.call(o,"get_status");}catch(e){}
    pu(bl,{ifname:i,ssid:ty(st)==OB&&st.ssid?st.ssid:"",freq:ty(st)==OB?ti(st.freq):0,channel:ty(st)==OB?ti(st.channel):0,band:""});
   }
  }
 }
 ensure_sub(ub,ifns,uup);
 let pbs={};for(let rk,rm in ri)if(ty(rm)==OB){let fi=bss_fi(rm);if(fi&&fi.op_class){let s=rm.ssid||"";pbs[s]=pbs[s]||[];pu(pbs[s],fi);}}
 let reqs=[],ts=0,ps=0;
 for(let bs in bl){
  let i=bs.ifname,cp=caps[i];if(!cp||!cp.req)continue;
  let lfi=bss_fi(bs),tl=pbs[bs.ssid]||[],sbl=filter(tl,pf=>!lfi||pf.band==lfi.band),pl_=len(sbl)?sbl:tl,tg=len(pl_)?pl_[(rr_i++)%len(pl_)]:lfi;
  if(!tg||!tg.op_class)continue;
  let hc=ty(ctx.get_clients)==FN?ctx.get_clients(i):N;
  if(hc==N&&ty(ctx.get_clients)!=FN)try{hc=ub.call(H+i,"get_clients");}catch(e){}
  if(ty(hc)!=OB||ty(hc.clients)!=OB)continue;
  for(let mc,cv in hc.clients){
   if(!vmac(mc))continue;
   let ml=lc(mc),sm=select_mode(cv,mb);
   if(!sm||(sm.mode==2&&ts>=MT)||(sm.mode==0&&ps>=MP)||(scd[ml]!=N&&(nw-scd[ml])<sm.cooldown))continue;
   let rq={addr:ml,mode:sm.mode,op_class:tg.op_class,channel:tg.ch,duration:sm.duration,bssid:BC};
   if(bs.ssid)rq.ssid=bs.ssid;if(cp.rd)rq.reporting_detail=0;
   try{ub.call(H+i,"rrm_beacon_req",rq);}catch(e){}
   scd[ml]=nw;if(sm.mode==2)ts++;else ps++;pu(reqs,{ifname:i,req:rq});
  }
 }
 return{sent:len(reqs),requests:reqs,summary:summary(nw,T)};
}

function selftest(){
 let a="AA:BB:CC:DD:EE:01",b="11:22:33:44:55:66",m=(x,u)=>select_mode({rrm:[x]},u),p=o=>parse_report(o,1e9),
     e4=op_class("2g",1)==81&&op_class("2g",14)==82&&op_class("5g",36)==115&&op_class("5g",52)==118&&
        op_class("5g",100)==121&&op_class("5g",149)==124&&op_class("5g",165)==125&&op_class("6g",37)==131&&
        op_class("5g",149)!=128&&op_class("5g",36)!=129,
     gt=m(0x42,50)&&m(0x42,50).mode==2&&m(0x73,50)&&m(0x73,50).mode==2&&m(0x12,1.2)&&m(0x12,1.2).mode==0&&!m(0x12,2.5)&&!m(0,0.1)&&!m(0x20,0.1),
     p1=p({address:a,bssid:b,"op-class":115,channel:36,"rep-mode":0,rcpi:95,rsni:76}),
     p2=p({address:a,bssid:b,"op-class":115,channel:36,rcpi:101,rsni:255}),
     p3=p({address:a,bssid:b,"op-class":124,channel:149,"rep-mode":0,rcpi:191,rsni:0}),
     p4=p({address:a,bssid:b,"op-class":124,channel:149,"rep-mode":0,rcpi:221,rsni:0}),
     p5=p({address:a,bssid:b,"op-class":115,channel:36,"rep-mode":0,rcpi:140,rsni:0}),
     pr=p1&&p1.rssi_dbm==-62.5&&p1.snr_db==28.0&&p2&&p2.rssi_dbm==-59.5&&p2.snr_db==N&&
        p3&&p3.rssi_dbm==-65.0&&p3.snr_db==N&&p4&&p4.rssi_dbm==-35.0&&p4.snr_db==N&&p5&&p5.rssi_dbm==-40.0&&
        !p({address:a,bssid:b,rcpi:191,rsni:255})&&!p({address:a,bssid:ZM,rcpi:100})&&!p({address:a,bssid:b,rcpi:255})&&!p({address:a,bssid:b,rcpi:221})&&!p({address:a,bssid:b,"rep-mode":2,rcpi:100}),
     ck=[{name:"table_e4",ok:!!e4},{name:"rrm_gate",ok:!!gt},{name:"rcpi_parse",ok:!!pr}],pa=0;
 for(let c in ck)if(c.ok)pa++;
 return{ok:pa==len(ck),passed:pa,total:len(ck),checks:ck};
}

return{op_class:op_class,freq_info:freq_info,select_mode:select_mode,parse_report:parse_report,ingest:ingest,prune:prune,summary:summary,ensure_sub:ensure_sub,tick:tick,stop:stop,selftest:selftest};
