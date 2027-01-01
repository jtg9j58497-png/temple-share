const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync(process.argv[2], 'utf8');
const rule = source.match(/\.ordinance-label, \.name-card > \.ordinance-label \{([^}]+)\}/)[1];
for (const declaration of ['width: 15.5rem','max-width: 100%','min-height: 2.4rem','font-size: 1.05rem','padding: .45rem .65rem','overflow-wrap: anywhere','font-family: var(--sans)']) {
  assert.ok(rule.includes(declaration), declaration);
}
assert.doesNotMatch(source,/\.simplified-ordinance-card > \.ordinance-label \{/);
assert.match(source,/\.compact-name-card > \.ordinance-label \{\s*margin: 0 auto;\s*\}/);
const snippet=source.slice(source.indexOf('function ordinanceLabel(type)'),source.indexOf('function syncNumberedNames('));
const context={document:{createElement:tag=>({tagName:tag.toUpperCase(),style:{},className:'',classList:{contains:c=>c==='ordinance-label'}})}};
vm.createContext(context);vm.runInContext(snippet,context);
const palette = {
 'Baptism and Confirmation':['#FFF3B0','#E2B600','#171717'],
 'Baptism':['#FFF3B0','#E2B600','#171717'],
 'Confirmation':['#FFE6CC','#F08024','#894410'],
 'Initiatory':['#F9DCDC','#E52D35','#8B2B2B'],
 'Endowment':['#EAE0F5','#8A4FD0','#593B7C'],
 'Sealing to Parents':['#DDEAF8','#247CE0','#205483'],
 'Sealing to Spouse':['#DCECE7','#179B61','#245C4A']
};
for (const [type,[fill,border,text]] of Object.entries(palette)) {
 const label=context.ordinanceLabel(type);
 assert.equal(label.textContent,type);
 assert.equal(label.style.backgroundColor,fill);
 assert.equal(label.style.border,'2px solid '+border);
 assert.equal(label.style.color,text);
}
console.log('Shared ordinance label dimensions, responsive bounds and all original colors passed');
