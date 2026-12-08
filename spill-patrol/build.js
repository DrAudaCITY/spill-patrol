#!/usr/bin/env node
/*
 * Builds SpillPatrol.rbxlx (a Roblox place file you can double-click to open in Studio)
 * from default.project.json and src/, using the same naming rules as Rojo:
 *   Name.server.luau -> Script, Name.client.luau -> LocalScript, Name.luau -> ModuleScript,
 *   folders -> Folder.
 * No dependencies. Usage: node build.js [output.rbxlx]
 */
'use strict';
const fs = require('fs');
const path = require('path');

const root = __dirname;
const out = path.resolve(process.argv[2] || path.join(root, 'SpillPatrol.rbxlx'));
const project = JSON.parse(fs.readFileSync(path.join(root, 'default.project.json'), 'utf8'));

let nextRef = 0;
const ref = () => 'RBX' + (nextRef++).toString(16).toUpperCase().padStart(32, '0');
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const cdata = (s) => '<![CDATA[' + s.replace(/]]>/g, ']]]]><![CDATA[>') + ']]>';

function item(className, name, children = [], source = null) {
  let props = `<string name="Name">${esc(name)}</string>`;
  if (source !== null) props += `<ProtectedString name="Source">${cdata(source)}</ProtectedString>`;
  return `<Item class="${className}" referent="${ref()}"><Properties>${props}</Properties>${children.join('')}</Item>`;
}

const SCRIPT_KINDS = [
  [/\.server\.luau?$/, 'Script'],
  [/\.client\.luau?$/, 'LocalScript'],
  [/\.luau?$/, 'ModuleScript'],
];

let scripts = 0;
function fromFile(file) {
  const base = path.basename(file);
  for (const [re, className] of SCRIPT_KINDS) {
    if (re.test(base)) {
      scripts++;
      const source = fs.readFileSync(file, 'utf8').replace(/^﻿/, '');
      return item(className, base.replace(re, ''), [], source);
    }
  }
  return null; // ignore non-script files
}

function fromDir(dir) {
  return fs.readdirSync(dir).sort().map((entry) => {
    const full = path.join(dir, entry);
    if (fs.statSync(full).isDirectory()) return item('Folder', entry, fromDir(full));
    return fromFile(full);
  }).filter(Boolean);
}

function fromNode(name, node) {
  const kids = Object.entries(node)
    .filter(([k]) => !k.startsWith('$'))
    .map(([k, v]) => fromNode(k, v));
  if (node.$path) {
    const full = path.join(root, node.$path);
    if (fs.statSync(full).isDirectory()) return item(node.$className || 'Folder', name, [...fromDir(full), ...kids]);
    return fromFile(full);
  }
  return item(node.$className || name, name, kids); // services: class name == name
}

const services = Object.entries(project.tree)
  .filter(([k]) => !k.startsWith('$'))
  .map(([k, v]) => fromNode(k, v));

const xml = '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" ' +
  'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" ' +
  'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">' +
  '<External>null</External><External>nil</External>' +
  services.join('') + '</roblox>\n';

fs.writeFileSync(out, xml, 'utf8');
console.log(`Built ${path.relative(process.cwd(), out)} (${scripts} scripts, ${(xml.length / 1024).toFixed(1)} KB)`);
