// Generates mac/Sources/Strings.swift from the Windows Strings.cs so both apps share every translation.
const fs = require('fs');
const [,, csFile, outFile] = process.argv;
const src = fs.readFileSync(csFile, 'utf8');
const lit = /"((?:[^"\\]|\\.)*)"/g;
const strs = s => [...s.matchAll(lit)].map(x => JSON.parse('"' + x[1] + '"'));
const names = strs(src.match(/Names = \{([^}]*)\}/)[1]);
const codes = strs(src.match(/Codes = \{([^}]*)\}/)[1]);
const sBlock = src.match(/static class S\s*\{([\s\S]*?)\}/)[1];
const consts = [...sBlock.matchAll(/(\w+) = (\d+)/g)];
const S = Object.fromEntries(consts.map(m => [m[1], +m[2]]));
const n = consts.length;

const table = {};
for (const m of src.matchAll(/\{ "(\w+)", new\[\] \{([\s\S]*?)\} \}/g)) table[m[1]] = strs(m[2]);

// Mac-only wording: "Start at login" instead of "Start with Windows".
const login = { en: 'Start at login', hinglish: 'Login pe chalu karo', hi: 'लॉगिन पर चालू करें', bn: 'লগইনে চালু করুন',
  mr: 'लॉगिनवर सुरू करा', te: 'లాగిన్‌లో ప్రారంభించు', ta: 'உள்நுழைவில் தொடங்கு', gu: 'લૉગિન પર શરૂ કરો',
  kn: 'ಲಾಗಿನ್‌ನಲ್ಲಿ ಪ್ರಾರಂಭಿಸು', ml: 'ലോഗിനിൽ ആരംഭിക്കുക', pa: 'ਲੌਗਇਨ ਤੇ ਸ਼ੁਰੂ ਕਰੋ' };
for (const c of codes) {
  const row = table[c];
  if (!row || row.length !== n) throw new Error(`${c}: ${row && row.length} strings, expected ${n}`);
  row[S.Startup] = login[c];
  row[S.Ask] = row[S.Ask].split('\n\n')[0];   // drop the "tray icon" hint
}

if (outFile.endsWith('.py')) {   // Linux app
  let py = '# GENERATED from Strings.cs by mac/genstrings.js. Do not edit by hand.\n\n\nclass S:\n';
  py += consts.map(m => `    ${m[1]} = ${m[2]}`).join('\n') + '\n\n\n';
  py += `CODES = ${JSON.stringify(codes)}\nNAMES = ${JSON.stringify(names)}\nTABLE = {\n`;
  for (const c of codes) py += `    ${JSON.stringify(c)}: [\n${table[c].map(s => '        ' + JSON.stringify(s)).join(',\n')},\n    ],\n`;
  py += '}\n';
  fs.writeFileSync(outFile, py, 'utf8');
  console.log('languages:', codes.length, 'strings each:', n);
  process.exit(0);
}

const q = s => JSON.stringify(s).replace(/\\u([0-9a-f]{4})/g, '\\u{$1}');   // Swift-style escapes
let out = '// GENERATED from windows/Strings.cs by genswift.js. Do not edit by hand.\nimport Foundation\n\nenum S {\n';
out += consts.map(m => `    static let ${m[1][0].toLowerCase() + m[1].slice(1)} = ${m[2]}`).join('\n') + '\n}\n\n';
out += `enum Lang {\n    static let codes = [${codes.map(q).join(', ')}]\n    static let names = [${names.map(q).join(', ')}]\n`;
out += '    static let table: [String: [String]] = [\n';
for (const c of codes) out += `        ${q(c)}: [\n${table[c].map(s => '            ' + q(s)).join(',\n')}\n        ],\n`;
out += '    ]\n}\n';
fs.writeFileSync(outFile, out, 'utf8');
console.log('languages:', codes.length, 'strings each:', n);
