import fs from 'node:fs'
fs.mkdirSync('dist/server',{recursive:true})
fs.writeFileSync('dist/server/index.js','const html='+JSON.stringify(fs.readFileSync('index.html','utf8').replace('<script>','<script>window.shortPoll=true;').replace('<link rel="manifest" href="app.webmanifest">',''))+';\n'+fs.readFileSync('worker.mjs'))
