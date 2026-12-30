import {rm,mkdir,copyFile,cp} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
const root=fileURLToPath(new URL('..',import.meta.url)),dist=join(root,'dist');
await rm(dist,{recursive:true,force:true});await mkdir(join(dist,'server'),{recursive:true});await mkdir(join(dist,'.openai'),{recursive:true});
await copyFile(join(root,'worker','index.js'),join(dist,'server','index.js'));await copyFile(join(root,'.openai','hosting.json'),join(dist,'.openai','hosting.json'));await cp(join(root,'drizzle'),join(dist,'drizzle'),{recursive:true});console.log('Built '+dist);
