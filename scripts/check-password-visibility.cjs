const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
class Element {
  constructor(id='') { this.id=id; this.dataset={}; this.type='password'; this.listeners={}; this.style={setProperty(){},removeProperty(){}}; }
  addEventListener(name,fn){(this.listeners[name]??=[]).push(fn)}
  emit(name, target=this, extra={}){for(const fn of this.listeners[name]??[])fn({target,...extra})}
  setAttribute(name,value){this[name]=value}
  contains(target){return target===this}
}
const doc=new Element(), win=new Element(), field=new Element('password'), form=new Element(), label=new Element(), toggle=new Element(), elsewhere=new Element();
doc.readyState='complete';doc.querySelectorAll=()=>[field];doc.createElement=()=>toggle;field.closest=()=>label;field.form=form;label.textContent='Password';label.after=()=>{};field.value='Fictional-testing-only';
vm.runInNewContext(fs.readFileSync(process.argv[2],'utf8'),{document:doc,window:win});
assert.equal(field.type,'password');
toggle.emit('click');assert.equal(field.type,'text');
doc.emit('pointerdown',toggle);field.emit('focusout',field,{relatedTarget:null});toggle.emit('click');
assert.equal(field.type,'password','Safari-style null relatedTarget must not break Hide Password');
doc.emit('pointerdown',toggle);toggle.emit('click');assert.equal(field.type,'text');
doc.emit('focusin',elsewhere);assert.equal(field.type,'password','moving focus outside masks');
toggle.emit('click');doc.emit('pointerdown',elsewhere);assert.equal(field.type,'password','clicking outside masks');
toggle.emit('click');form.emit('submit');assert.equal(field.type,'password');
toggle.emit('click');form.emit('reset');assert.equal(field.type,'password');
toggle.emit('click');win.emit('pagehide');assert.equal(field.type,'password');
toggle.emit('click');doc.hidden=true;doc.emit('visibilitychange');assert.equal(field.type,'password');
assert.equal(field.value,'Fictional-testing-only','credential left unchanged');
console.log('Toggle with Safari-style blur, outside focus/pointer, submit, reset, visibility and pagehide passed');
