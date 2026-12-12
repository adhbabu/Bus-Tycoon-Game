#!/usr/bin/env node
// Yeni logodan (Tools/logo/emblem.svg + wordmark.svg) mağaza görsellerini üretir:
//   Assets/_Project/Art/AppIcon.png        1024×1024  Unity uygulama simgesi (Android + iOS)
//   store/app-store/AppIcon-1024.png       1024×1024  App Store simgesi (saydamlık yok)
//   store/google-play/icon-512.png          512×512   Google Play simgesi
//   store/google-play/feature-graphic.png  1024×500   Google Play öne çıkan görsel
//   Assets/_Project/Resources/BusTycoon/UI/logo_emblem.png  384×384  oyundaki giriş ekranı rozeti (saydam, taçsız)
// Simge tam kare çizilir (altın çerçeve ve köşe yuvarlatma yok): mağaza ve telefon kendi maskesini uygular.
// Kullanım: node Tools/render_logo_art.js   (Playwright + Chromium gerekir)
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const repo = path.dirname(__dirname);
const read = (p) => fs.readFileSync(path.join(repo, p), 'utf8').replace(/<!--[\s\S]*?-->/, '');
// Mağaza görsellerinde taç yok: yalnız otobüs, şehir silueti ve yol.
const emblem = read('Tools/logo/emblem.svg').replace(/<!-- taç -->\s*<g>[\s\S]*?<\/g>/, '');
if (emblem.includes('url(#gold)" stroke="#A8661A"')) throw new Error('taç kaldırılamadı');
// Taç gidince boşalan üst kısmı doldurmak için otobüs biraz büyütülüp yukarı alınır.
const emblemNoCrown = emblem
  .replace('<!-- aynalar -->', '<g transform="translate(256 262) scale(1.12) translate(-256 -283)">')
  .replace('</svg>', '</g></svg>')
  .replace('<ellipse cx="256" cy="408" rx="132" ry="14"', '<ellipse cx="256" cy="410" rx="150" ry="15"');
const wordmark = read('Tools/logo/wordmark.svg');
const mapJpg = fs.readFileSync(path.join(repo, 'Assets/StreamingAssets/Map/map.jpg')).toString('base64');

// Tam kare simge: çerçeveyi kaldır, arka planı ve kırpmayı bütün kareye yay, içeriği biraz büyüt.
const squareIcon = emblemNoCrown
  .replace('<rect x="16" y="16" width="480" height="480" rx="116" fill="url(#rim)"/>', '')
  .replace('<rect x="24" y="24" width="464" height="464" rx="108" fill="url(#bg)"/>', '<rect width="512" height="512" fill="url(#bg)"/>')
  .replace('<rect x="24" y="24" width="464" height="464" rx="108"/>', '<rect width="512" height="512"/>')
  .replace('viewBox="0 0 512 512"', 'viewBox="22 30 468 468"');
if (squareIcon === emblemNoCrown || !squareIcon.includes('viewBox="22 30 468 468"')) throw new Error('emblem.svg beklenen biçimde değil');

const SCALE = 4; // 4 kat büyük çizilir; Tools/sharpen_art.py küçültüp netleştirir
const page = (w, h, body) => `<!doctype html><html><head><meta charset="utf-8"><style>
  html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;background:#0A151B}
  svg{display:block}
</style></head><body>${body}</body></html>`;

const iconHtml = page(1024, 1024, squareIcon.replace(/width="512" height="512"/, 'width="1024" height="1024"'));

// Oyundaki giriş ekranı rozeti: altın çerçeveli, taçsız (mağaza simgesiyle aynı otobüs), saydam arka plan.
const emblemHtml = page(384, 384, emblemNoCrown.replace('width="512" height="512"', 'width="384" height="384"'))
  .replace('background:#0A151B', 'background:transparent');

const featureHtml = page(1024, 500, `
  <div style="position:absolute;inset:0;background:url(data:image/jpeg;base64,${mapJpg}) 60% 62%/1500px auto;filter:blur(1.5px) brightness(.42) saturate(.8)"></div>
  <div style="position:absolute;inset:0;background:radial-gradient(ellipse at 75% 45%,rgba(42,85,96,.55),rgba(10,21,27,.2) 45%,rgba(6,13,17,.85) 100%)"></div>
  <div style="position:absolute;left:34px;top:46px;width:600px">
    ${wordmark.replace('width="1400" height="420"', 'width="600" height="180"')}
    <div style="font:600 25px Inter,sans-serif;color:#F1F4F5;text-align:center;margin-top:26px;letter-spacing:.2px">Hat aç · Bileti fiyatla · Filonu büyüt</div>
    <div style="font:500 21px Inter,sans-serif;color:#7FD6C4;text-align:center;margin-top:14px">221 şehir · 36 ülke · dolmuştan VIP'e</div>
  </div>
  <div style="position:absolute;right:58px;top:50px;width:400px;height:400px;filter:drop-shadow(0 18px 30px rgba(0,0,0,.6))">
    ${emblemNoCrown.replace('width="512" height="512"', 'width="400" height="400"')}
  </div>`);

(async () => {
  const browser = await chromium.launch();
  const shot = async (html, w, h, out, transparent = false) => {
    const p = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: SCALE });
    await p.setContent(html);
    await p.evaluate(() => document.fonts.ready);
    await p.screenshot({ path: out, omitBackground: transparent });
    await p.close();
  };
  const out = (p) => path.join(repo, p);
  await shot(iconHtml, 1024, 1024, out('Assets/_Project/Art/AppIcon.png'));
  fs.copyFileSync(out('Assets/_Project/Art/AppIcon.png'), out('store/app-store/AppIcon-1024.png'));
  await shot(iconHtml.replace('width:1024px;height:1024px', 'width:512px;height:512px').replace('width="1024" height="1024"', 'width="512" height="512"'), 512, 512, out('store/google-play/icon-512.png'));
  await shot(featureHtml, 1024, 500, out('store/google-play/feature-graphic.png'));
  await shot(emblemHtml, 384, 384, out('Assets/_Project/Resources/BusTycoon/UI/logo_emblem.png'), true);
  await browser.close();
  require('child_process').execFileSync('python3', [path.join(__dirname, 'sharpen_art.py')], { stdio: 'inherit' });
  console.log('Mağaza görselleri güncellendi.');
})();
