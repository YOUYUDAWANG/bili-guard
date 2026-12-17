#!/usr/bin/env node
/**
 * Keeps extension/src/engine-global.js and extension/rules/default-rules.json
 * strictly synced with core-js/engine.mjs and rules/default-rules.json.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const rulesSrc = path.join(root, 'rules/default-rules.json');
const rulesDst = path.join(root, 'extension/rules/default-rules.json');
fs.mkdirSync(path.dirname(rulesDst), { recursive: true });
fs.copyFileSync(rulesSrc, rulesDst);

let engineSrc = fs.readFileSync(path.join(root, 'core-js/engine.mjs'), 'utf8');
engineSrc = engineSrc.replace(/^export /gm, '');
const wrapped = `/* AUTO-SYNCED from core-js/engine.mjs — do not edit manually */\n(function (root) {\n${engineSrc}\n  root.__BiliGuardEngine = BiliGuardEngine;\n  root.__BiliGuardParseUidList = parseUidListText;\n})(window);\n`;
fs.writeFileSync(path.join(root, 'extension/src/engine-global.js'), wrapped, 'utf8');
console.log('Synced extension/rules/default-rules.json & extension/src/engine-global.js');
