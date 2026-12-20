// ark-rrmd-btm.uc - Soft BTM Steering (Airtime + Sticky Flow/VoIP-Aware + 11k Fusion; lazy-loaded, 0 B RAM solo/conservative)
let ty=type,len=length,pu=push,sb=substr,N=null,T=!0,F=!1,H="hostapd.",RD="residential",G2="2g",BT="bss_transition_request",GC="get_clients",
mn=(a,b)=>a<b?a:b,mx=(a,b)=>a>b?a:b,rnd=x=>x>=0?int(x+0.5):-int(-x+0.5),r1=x=>rnd(x*10)/10.0,
to=x=>ty(x)=="object",ta=x=>ty(x)=="array",ts=x=>ty(x)=="string",ish=s=>ts(s)&&sb(s,0,8)==H,
tf=(v,d)=>{let t=ty(v),s;return t=="int"||t=="double"?+v:ts(v)&&(s=trim(v))&&match(s,/^-?[0-9]+(\.[0-9]+)?$/)?+s:(d??0);},
ti=(v,d)=>int(tf(v,d??0)),vif=s=>ts(s)&&!!match(s,/^[A-Za-z0-9._-]+$/),vmac=s=>ts(s)&&!!match(s,/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/),
BLD=[120,300,900,1800,3600],tf_={};

function run(nw,cf,bi,st,m,cx){
 let pf=(cf&&cf.roaming_profile)||RD,ac=[];if(pf=="conservative")return ac;
 let d_=pf=="dense",ut=d_?55:65,dr=d_?20:30,lb=(bi&&bi.local_bss)||[],sf=(r,u)=>r-0.25*mx(0,u-40),
     hl=st.hls=st.hls||{},cd=st.bcd=st.bcd||{},sh_=st.shs=st.shs||{},bf=st.bbf=st.bbf||{},sn_=st.bsnt=st.bsnt||{},
     b11={},k11=(bi&&bi.beacon_11k)||(st&&st.beacon_11k),seen={};
 for(let e in (k11&&ta(k11.entries)?k11.entries:[]))if(e&&vmac(e.sta)&&vmac(e.bssid)&&e.rssi_dbm!=N&&(nw-ti(e.ts))<=120){let rv=tf(e.rssi_dbm,-99);if(rv<=-15&&rv>=-105)b11[lc(e.sta)+"|"+lc(e.bssid)]=rv;}
 for(let k,t in cd)if(t<=nw)delete cd[k];
 for(let bs in lb){
  let fn=bs&&bs.ifname;if(!vif(fn))continue;
  let ub_=tf(bs.u_busy_pct),cl=bs.clients||[],hi=0;
  if(ub_>ut){if(hl[fn]==N)hl[fn]=nw;if(mx(nw-ti(hl[fn],nw),ti(bs.high_load_sec))>=dr&&len(cl)>=3)hi=1;}else delete hl[fn];
  let sk=(bs.band!=G2),smax=d_?-68:-70,smin=d_?-78:-82,spmn=d_?-70:-72,sdlt=d_?8:10,shys=d_?15:30;
  if((!hi&&!sk)||!cx.abtm(fn,m))continue;
  let sn=0;
  for(let c in cl){
   if(sn>=2||!c||!vmac(c.mac))continue;
   let mc=lc(c.mac),ck=mc+"@"+fn;seen[ck]=1;
   let lr=tf(c.signal),ec=c.extended_capabilities,cb=c.btm===T||c["bss-transition-management"]===T||(ta(ec)&&len(ec)>2&&(ti(ec[2])&8));
   if(!cb)continue;
   if(lr>smax)delete sh_[ck];
   if(cd[mc]&&cd[mc]>nw)continue;
   let prs=[];
   for(let pr in c.peers||[]){
    if(!pr||(pr.ssid&&bs.ssid&&pr.ssid!=bs.ssid)||(bs.band!=G2&&pr.band==G2))continue;
    let pb=vmac(pr.bssid)?lc(pr.bssid):"",kr=pb?b11[mc+"|"+pb]:N,ug=pr.rssi_dbm!=N?tf(pr.rssi_dbm,-99):N,pg=ug!=N?ug:(kr!=N?kr:-99);
    if(kr!=N&&kr<=-15&&kr>=-105&&kr>pg&&(ug==N||(kr-ug)<30))pg=kr;
    pu(prs,{p:pr,r:pg});
   }
   let bp=N,bc=0,sl=sf(lr,ub_),rsn="";
   if(hi&&!c.active_flow&&lr<=-65&&lr>=-76){
    bc=sl+3;
    for(let q in prs){if(q.r<-75)continue;let sc=sf(q.r,tf(q.p.u_busy_pct));if(sc>=bc){bc=sc;bp=q.p;rsn="airtime_soft_btm";}}
   }else if(sk&&!c.active_flow&&lr<=smax&&lr>=smin){
    if(sh_[ck]==N)sh_[ck]=nw;
    if(mx(nw-ti(sh_[ck],nw),ti(c.sticky_sec))>=shys){
     let br=-999;
     for(let q in prs){if(q.r>=spmn&&(q.r-lr)>=sdlt&&q.r>br){br=q.r;bp=q.p;bc=q.r;sl=lr;rsn="sticky_soft_btm";}}
    }
   }
   if(!bp)continue;
   let nr=cx.bnr(bp),nb_=nr?[nr]:[],rq={addr:mc,disassociation_imminent:F,abridged:T,validity_period:100};
   if(nr)rq.neighbors=nb_;
   cx.ubc(H+fn,BT,rq,m);
   let stp_=sn_[ck]&&nw-ti(sn_[ck])<4200?mn(len(BLD)-1,ti(bf[ck])+1):0;
   bf[ck]=stp_;sn_[ck]=nw;cd[mc]=nw+BLD[stp_];delete sh_[ck];st.btm_sent=(st.btm_sent||0)+1;sn++;
   pu(ac,{ts:nw,iface:fn,mac:mc,reason:rsn,backoff_sec:BLD[stp_],target_bssid:bp.bssid||"",local_score:r1(sl),target_score:r1(bc),disassociation_imminent:F,abridged:T,kick:F,neighbors:nb_});
  }
 }
 for(let ck in keys(sh_))if(!seen[ck])delete sh_[ck];
 for(let ck in keys(sn_))if(!seen[ck]&&(nw-ti(sn_[ck]))>4200){delete bf[ck];delete sn_[ck];}
 return ac;
}

function tick(nw,cf,li,ri,gc,b11,st,cx){
 let lb=[],snm={};
 for(let lk,lv in li||{}){
  if(!ish(lk)||!lv)continue;
  let hc=cx.ubc(lk,GC),cl=[],s0=lv.ssid||"",fn=sb(lk,8);
  if(hc&&to(hc.clients))for(let mc,cv in hc.clients){
   let ml=lc(mc),ck=ml+"@"+fn;snm[ck]=1;
   let tb=tf(cv.bytes&&cv.bytes.rx)+tf(cv.bytes&&cv.bytes.tx),tp=tf(cv.packets&&cv.packets.rx)+tf(cv.packets&&cv.packets.tx),pv=tf_[ck],af=F;
   if(pv&&nw>pv.t&&tb>=pv.b&&tp>=pv.p){
    let dt_=nw-pv.t,bps=(tb-pv.b)/dt_,pps=(tp-pv.p)/dt_,ap=pps>0?(bps/pps):999;
    af=bps>=25600||pps>=30||(pps>=15&&ap<350);
   }
   tf_[ck]={t:nw,b:tb,p:tp};
   let pr=[],gm=(gc&&gc[ml])||{},sb_={};
   for(let rk,rv in gm)if(!ish(rk)&&rv&&rv.signal!=N){
    let rm=ri[rk],fq=rm&&ti(rm.freq);
    if(rm&&rm.ssid==s0){if(rm.bssid)sb_[lc(rm.bssid)]=1;pu(pr,{bssid:rm.bssid||"",ssid:s0,band:cx.bof(fq),freq:fq,channel:ti(rm.channel),rssi_dbm:tf(rv.signal,-90),u_busy_pct:tf(rm.load),rrm_nr:rm.rrm_nr});}
   }
   for(let rk,rm in ri||{})if(rm&&rm.ssid==s0&&rm.bssid&&!sb_[lc(rm.bssid)]){
    let fq=ti(rm.freq);
    pu(pr,{bssid:rm.bssid,ssid:s0,band:cx.bof(fq),freq:fq,channel:ti(rm.channel),rssi_dbm:N,u_busy_pct:tf(rm.load),rrm_nr:rm.rrm_nr});
   }
   pu(cl,{mac:ml,signal:tf(cv.signal,-60),extended_capabilities:cv.extended_capabilities,active_flow:af,peers:pr});
  }
  pu(lb,{ifname:fn,ssid:s0,band:cx.bof(ti(lv.freq)),u_busy_pct:tf(lv.load),clients:cl});
 }
 for(let k in keys(tf_))if(!snm[k])delete tf_[k];
 return run(nw,cf,{local_bss:lb,beacon_11k:b11},st,N,cx);
}

function stop(){tf_={};}

return{run:run,tick:tick,stop:stop};
