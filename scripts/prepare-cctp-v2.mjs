#!/usr/bin/env node
// Prepare deployment arguments and boundary probes. Never deploys, signs or changes live config.
import fs from "node:fs";
import path from "node:path";
import { encodeFunctionData, encodePacked, parseAbi, pad, toHex } from "viem";
const state = path.resolve(process.argv[2] || ".sail");
const out = path.resolve(process.argv[3] || path.join(state, "runtime/cctp-v2"));
const account = JSON.parse(fs.readFileSync(path.join(state,"account.json"),"utf8"));
const cfg = JSON.parse(fs.readFileSync(path.join(state,"portfolio.json"),"utf8"));
// Verified against Circle's canonical registry; old addresses remain for legacy redemptions.
const messenger = "0x28b5a0e9C621a5BadaA536219b3a228C8168cf5d";
const transmitter = "0x81D40F21F12A8F0E3252Bccb954D722d4c464B64";
const domains = {1:0,8453:6};
const cap = BigInt(Math.round(cfg.bridge.maxPerTxUsd*1e6));
if(cap <= 0n)throw Error("A positive transfer cap is required");
const abi = parseAbi([
 "function depositForBurn(uint256,uint32,bytes32,address,bytes32,uint256,uint32)",
 "function approve(address,uint256)","function receiveMessage(bytes,bytes)"
]);
const zero=pad("0x",{size:32}), self=pad(account.safe,{size:32});
const other="0x000000000000000000000000000000000000dEaD";
const write=(name,value)=>fs.writeFileSync(path.join(out,name),JSON.stringify(value,(_,v)=>typeof v==="bigint"?v.toString():v,2)+"\n");
fs.mkdirSync(out,{recursive:true});
for(const chain of [8453,1]){
 const dest=chain===8453?1:8453;
 const usdc=cfg.settlement[chain].address;
 write(`args-${chain}.json`,[messenger,transmitter,usdc,domains[chain],[domains[dest]],cap]);
 const probes=[];
 const add=(label,target,fn,args,expect="fail",value="0")=>probes.push({label,target,calldata:encodeFunctionData({abi,functionName:fn,args}),value,expect});
 const burn=[5_000_000n,domains[dest],self,usdc,zero,0n,2000];
 add("valid standard burn",messenger,"depositForBurn",burn,"pass");
 const variants=[[0,0n],[0,cap+1n],[1,99],[2,pad(other,{size:32})],[3,other],[4,self],[5,1n],[6,1000]];
 for(const [i,v]of variants){const args=[...burn];args[i]=v;add(`reject burn field ${i} = ${v}`,messenger,"depositForBurn",args);}
 add("reject wrong burn target",other,"depositForBurn",burn);
 add("reject burn with native value",messenger,"depositForBurn",burn,"fail","1");
 add("bounded approval",usdc,"approve",[messenger,cap],"pass");
 add("allow allowance reset",usdc,"approve",[messenger,0n],"pass");
 add("reject over-cap approval",usdc,"approve",[messenger,cap+1n]);
 add("reject infinite approval",usdc,"approve",[messenger,2n**256n-1n]);
 add("reject wrong spender",usdc,"approve",[other,cap]);
 add("reject wrong token",other,"approve",[messenger,cap]);
 add("reject approval native value",usdc,"approve",[messenger,cap],"fail","1");
 const message=encodePacked(
  ["uint32","uint32","uint32","bytes32","bytes32","bytes32","bytes32","uint32","uint32",
   "uint32","bytes32","bytes32","uint256","bytes32","uint256","uint256","uint256"],
  [1,domains[dest],domains[chain],pad("0x01",{size:32}),pad(messenger,{size:32}),pad(messenger,{size:32}),zero,2000,2000,
   1,pad(cfg.settlement[dest].address,{size:32}),self,5_000_000n,self,0n,0n,0n]);
 add("valid mint boundary (Circle separately verifies attestation)",transmitter,"receiveMessage",[message,"0xabcd"],"pass");
 const mutate=(m,offset,bytes,value)=>m.slice(0,2+offset*2)+toHex(value,{size:bytes}).slice(2)+m.slice(2+(offset+bytes)*2);
 for(const [offset,bytes,value]of [[0,4,0],[4,4,99],[8,4,99],[44,32,1n],[76,32,1n],[108,32,1n],
  [140,4,1000],[144,4,1000],[148,4,0],[184,32,1n],[216,32,0n],[216,32,cap+1n],
  [248,32,1n],[280,32,1n],[312,32,1n],[344,32,1n]])
  add(`reject mint field at ${offset}`,transmitter,"receiveMessage",[mutate(message,offset,bytes,value),"0xabcd"]);
 add("reject wrong mint target",other,"receiveMessage",[message,"0xabcd"]);
 add("reject mint native value",transmitter,"receiveMessage",[message,"0xabcd"],"fail","1");
 add("reject hook bytes",transmitter,"receiveMessage",[message+"ab","0xabcd"]);
 add("reject empty attestation",transmitter,"receiveMessage",[message,"0x"]);
 write(`probes-${chain}.json`,probes);
}
write("plan.json",{safe:account.safe,chains:[8453,1],maxPerTxUsdc:cfg.bridge.maxPerTxUsd,
 messenger,transmitter,finality:2000,maxFee:0,approval:"agent-managed, limited to the configured per-transfer cap",
 activation:"Register both permissions and verify bounds before adding bridge.cctpV2; retain all legacy maps for old burns."});
console.log(`Prepared deployment arguments and boundary probes in ${out}`);
