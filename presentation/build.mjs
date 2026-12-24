// Bundles src/ into ONE offline file: dist/index.html (JS, CSS, fonts and 3D engine all inlined).
// Usage:  npm install && npm run build      then open dist/index.html (double-click works, no server).
import { createRequire } from 'node:module';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const req = createRequire(join(here, 'package.json'));
const { build } = req(req.resolve('esbuild', { paths: [process.env.PRES_MODULES || join(here, 'node_modules'), here] }));
// PRES_MODULES lets you keep node_modules outside a synced folder (e.g. OneDrive).
const nodePaths = process.env.PRES_MODULES ? [process.env.PRES_MODULES] : [];

const result = await build({
  entryPoints: [join(here, 'src/main.js')],
  bundle: true,
  minify: true,
  write: false,
  outdir: join(here, 'dist'),
  format: 'iife',
  target: 'es2020',
  nodePaths,
  loader: { '.woff2': 'dataurl', '.json': 'json' },
  legalComments: 'none',
  logLevel: 'info',
});

let js = '', css = '';
for (const f of result.outputFiles) {
  if (f.path.endsWith('.js')) js = f.text;
  else if (f.path.endsWith('.css')) css = f.text;
}
// Fonts are embedded as base64 so the file works offline (Instrument Serif, Geist, Geist Mono; SIL OFL).
const modRoot = process.env.PRES_MODULES || join(here, 'node_modules');
const fonts = [
  ['Instrument Serif', 'instrument-serif', 'instrument-serif-latin-400-normal', 400],
  ['Geist', 'geist-sans', 'geist-sans-latin-400-normal', 400],
  ['Geist', 'geist-sans', 'geist-sans-latin-500-normal', 500],
  ['Geist', 'geist-sans', 'geist-sans-latin-600-normal', 600],
  ['Geist Mono', 'geist-mono', 'geist-mono-latin-400-normal', 400],
  ['Geist Mono', 'geist-mono', 'geist-mono-latin-500-normal', 500],
];
const fontCss = fonts.map(([fam, pkg, file, w]) => {
  const b64 = readFileSync(join(modRoot, '@fontsource', pkg, 'files', file + '.woff2')).toString('base64');
  return `@font-face{font-family:"${fam}";font-weight:${w};font-style:normal;font-display:block;src:url(data:font/woff2;base64,${b64}) format("woff2")}`;
}).join('');
const tpl = readFileSync(join(here, 'src/template.html'), 'utf8');
const html = tpl
  .replace('/*__CSS__*/', () => fontCss + css)
  .replace('/*__JS__*/', () => js.replace(/<\/script/gi, '<\\/script'));

mkdirSync(join(here, 'dist'), { recursive: true });
writeFileSync(join(here, 'dist/index.html'), html);
console.log(`dist/index.html  ${(html.length / 1024).toFixed(0)} KiB (standalone, offline)`);
