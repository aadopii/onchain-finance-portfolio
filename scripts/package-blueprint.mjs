// Build the themed blueprint from a reviewed Portfolio factory plus this repository's basket.
// Usage: node scripts/package-blueprint.mjs <factory-dir> <sailor-cli.js> <output.tar.gz>
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const [factoryArg,cliArg,outArg]=process.argv.slice(2);
if(!factoryArg||!cliArg||!outArg)throw new Error('Expected factory directory, CLI file, and output archive');
const factory=path.resolve(factoryArg), cli=path.resolve(cliArg), out=path.resolve(outArg);
const stage=fs.mkdtempSync(path.join(os.tmpdir(),'onchain-blueprint-'));
try {
 fs.cpSync(factory,stage,{recursive:true,filter:src=>!['node_modules','out','cache','.git'].includes(path.basename(src))});
 // The shared factory may still contain V1. Ship the reviewed runtime and onboarding together.
 for(const rel of [
  'basket.json','README.md','AGENTS.md','soul.md','dashboard/server.mjs','.sail/share.json',
  'package.json','src/agent.ts','src/agent.test.ts','src/cctp-v2.ts',
  'contracts/mandates/CctpV2BridgePermission.sol','contracts/test/CctpV2BridgePermission.t.sol',
  'scripts/prepare-cctp-v2.mjs','docs/CCTP_V2_MIGRATION.md',
  '.agents/skills/sailor-bridge/SKILL.md','.agents/skills/sailor-portfolio/SKILL.md',
  '.agents/skills/sailor-portfolio/references/portfolio-config.md',
 ]) {
  fs.mkdirSync(path.dirname(path.join(stage,rel)),{recursive:true});
  fs.copyFileSync(path.join(root,rel),path.join(stage,rel));
 }
 const result=spawnSync(process.execPath,[cli,'harbor','publish','--local','--out',out],{cwd:stage,stdio:'inherit',env:{...process.env,COPYFILE_DISABLE:'1'}});
 if(result.status!==0)throw new Error('Blueprint packaging failed');
}finally{fs.rmSync(stage,{recursive:true,force:true});}
