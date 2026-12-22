'use strict';
const $ = id => document.getElementById(id);
const key = location.hash.slice(1) || sessionStorage.getItem('opsKey') || '';
sessionStorage.setItem('opsKey',key);
history.replaceState(null,'','/');
const term = new Terminal({cursorBlink:true,fontSize:14,fontFamily:'Menlo, Consolas, monospace',
  lineHeight:1.25,scrollback:5000,theme:{background:'#141826',foreground:'#e0e6fa',cyan:'#69e3cb',brightCyan:'#72ead1'}});
const fit = new FitAddon.FitAddon();
term.loadAddon(fit);
term.open($('terminal'));
const names = {postgres:'PostgreSQL',mysql:'MySQL',oracle:'Oracle'};
const versions = {postgres:'PostgreSQL 16 → 17',mysql:'MySQL 8.4',oracle:'Oracle Free'};
let books, engine='postgres', index=0, passed=0, token='', busy=false, running=false;
async function api(path,data={}) {
  const response=await fetch('/'+path,{method:'POST',headers:{'X-Key':key,'Content-Type':'application/json'},body:JSON.stringify({token,...data})});
  const result=await response.json();
  if (!response.ok) throw Error(result.error);
  return result;
}
function size(){return {cols:term.cols,rows:term.rows};}
new ResizeObserver(()=>{
  fit.fit();
  if(token) api('resize',size()).catch(report);
}).observe($('terminal'));
function report(err){term.writeln('\r\n\x1b[31m'+err.message+'\x1b[0m');}
function render(){
  const list=books[engine], item=list[index];
  $('platform').textContent=versions[engine];
  $('count').textContent=passed+' / '+list.length;
  $('bar').max=list.length;
  $('bar').value=passed;
  $('label').textContent='EXERCISE '+String(index+1).padStart(2,'0')+' / '+list.length;
  $('title').textContent=item.title;
  $('goal').textContent=item.goal;
  $('code').textContent=item.code;
  $('tip').textContent=busy?'First launch can take several minutes.':!token?'Start a sandbox to practice in Linux.':
    passed===list.length?'Workshop complete. Explore the shell or stop.':
    running?'Running in the sandbox…':index!==passed?'Select exercise '+(passed+1)+' to continue.':'Use a fresh Bash prompt. Type next or click Run exercise.';
  $('status').textContent=busy?'Working…':token?'● Connected':'Stopped';
  $('status').className=token?'live':'';
  $('power').textContent=busy?'Please wait…':token?'Stop sandbox':'Start sandbox';
  $('power').className=token?'stop':'';
  $('power').disabled=busy;
  $('run').disabled=busy||running||!token||index!==passed;
  for(const b of $('engines').children){
    b.className=b.id===engine?'selected':'';
    b.disabled=busy;
  }
  $('steps').replaceChildren(...list.map((step,i)=>{
    const b=document.createElement('button'), n=document.createElement('b');
    n.textContent=i<passed?'✓':String(i+1).padStart(2,'0');
    b.append(n,step.title);
    b.className=(i===index?'selected ':'')+(i<passed?'done':'');
    b.onclick=()=>{index=i;render();};
    return b;
  }));
}
term.parser.registerOscHandler(777,s=>{
  if(Number(s)===passed+1 && passed<books[engine].length){
    passed++;index=Math.min(passed,books[engine].length-1);
    running=false;render();
  }
  return true;
});
let writes=Promise.resolve();
function send(input){
  if(!token)return;
  const id=token;
  writes=writes.then(()=>id===token?api('write',{input}):null).catch(report);
}
term.onData(send);
async function read(id){
  if(!id||token!==id)return;
  try{
    const {out}=await api('read');
    if(token!==id)return;
    if(out){
      const text=atob(out);
      if(text.includes('failed. Inspect') || text.includes('^C')){running=false;render();}
      term.write(Uint8Array.from(text,c=>c.charCodeAt(0)));
    }
    setTimeout(()=>read(id),out?10:90);
  }catch(e){if(id===token){token='';running=false;report(e);render();}}
}
function welcome(){
  term.reset();
  term.writeln('\r\n  \x1b[1;36mDBA Ops Lab\x1b[0m  /  '+versions[engine]);
  term.writeln('\r\n  Start a sandbox to open a live Bash shell.');
  term.writeln('  Use the guided exercises or type your own commands.');
  term.writeln('\r\n  \x1b[90mExamples   dba-tools    ps -ef    df -h    free -m\x1b[0m');
}
async function stop(){
  if(!confirm('Discard this sandbox and its data?'))return false;
  busy=true;render();
  try{await api('stop');token='';passed=index=0;running=false;welcome();return true;}
  catch(e){report(e);return false;}
  finally{busy=false;render();}
}
$('power').onclick=async()=>{
  if(token)return stop();
  busy=true;passed=index=0;render();term.reset();
  term.writeln('Preparing '+versions[engine]+' … Downloading missing images and checking readiness.');
  try{
    const data=await api('start',{engine,...size()});
    token=data.token;
    term.reset();term.focus();read(token);
  }catch(e){
    report(e);
    if(e.message.includes('sandbox is running') && confirm('A previous session is running. Discard it?'))await api('stop');
  }finally{busy=false;render();}
};
$('run').onclick=()=>{running=true;render();send('next\r');term.focus();};
$('clear').onclick=()=>{term.clear();term.focus();};
$('expand').onclick=()=>{document.querySelector('.shell').classList.toggle('big');term.focus();};
$('commands').onclick=()=>$('details').showModal();
$('close').onclick=()=>$('details').close();
$('power').disabled=true;
api('books').then(data=>{
  books=data;
  for(const [id,text] of Object.entries(names)){
    const b=document.createElement('button');
    b.id=id;b.textContent=text;
    b.onclick=async()=>{
      if(id===engine || (token && !await stop()))return;
      engine=id;passed=index=0;render();welcome();
    };
    $('engines').append(b);
  }
  render();welcome();
}).catch(report);
