// Reels üreticisi: HTML sahnesini kare kare çizer, sesleri karıştırır, 1080x1920 MP4 yazar.
//   node Tools/reels/render.js gun01 cikti.mp4 [--voice ses.mp3] [--stills 1,5,9] [--giris kareler/ | giris.mp4] [--muzik muzik.mp3 | --muziksiz]
// Gün 1'in haritası ve şehir listesi oyunun ilk sürümünden (git geçmişi) okunur.
const { chromium } = require('playwright'), { execFileSync, spawn } = require('child_process'), fs = require('fs'), path = require('path'), os = require('os');
const [ep, out] = process.argv.slice(2), opt = n => { const i = process.argv.indexOf('--' + n); return i > 0 ? process.argv[i + 1] : null; };
const root = path.join(__dirname, '../..'), cfg = JSON.parse(fs.readFileSync(path.join(__dirname, ep + '.json')));
const REV = '5b94975', RES = 'Assets/_Project/Resources/BusTycoon/', FPS = 30;
const old = f => execFileSync('git', ['show', `${REV}:${RES}${f}`], { cwd: root, maxBuffer: 1 << 26 });
// giriş kareleri: --giris klasör ya da .mp4; verilmezse giris/gece.mp4 (gece şehir çekimi) kullanılır
const gece = path.join(__dirname, 'giris/gece.mp4'), gsrc = opt('giris') || (fs.existsSync(gece) ? gece : null);
if (gsrc) {
  let d = path.resolve(gsrc);
  if (/\.mp4$/.test(d)) { const t = fs.mkdtempSync(path.join(os.tmpdir(), 'giris-')); execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', d, '-q:v', '2', path.join(t, 'k%03d.jpg')]); d = t; }
  cfg.giris = fs.readdirSync(d).filter(f => /\.(png|jpg)$/.test(f)).sort().map(f => 'file://' + path.join(d, f));
}
(async () => {
  const b = await chromium.launch(), map = 'data:image/png;base64,' + old('map.png').toString('base64'), csv = old('cities.csv').toString();
  const open = async () => {
    const pg = await b.newPage({ viewport: { width: 1080, height: 1920 } });
    pg.on('pageerror', e => { console.error(e); process.exit(1); });
    await pg.goto('file://' + path.join(__dirname, ep + '.html'));
    await pg.evaluate(([c, s, m]) => init(c, s, m), [cfg, csv, map]);
    return async (t, o) => { await pg.evaluate(t => render(t), t); return pg.screenshot(o); };
  };
  if (opt('stills')) { const shot = await open(); for (const t of opt('stills').split(',')) await shot(+t, { path: `${out}-${t}.png` }); return b.close(); }
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'reel-')), v = path.join(tmp, 'v.mp4'), total = Math.round(cfg.duration * FPS), JOBS = Math.min(4, os.cpus().length);
  const parts = await Promise.all([...Array(JOBS).keys()].map(async k => {
    const shot = await open(), f = path.join(tmp, `p${k}.mp4`);
    const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-c:v', 'mjpeg', '-r', FPS, '-i', '-', '-c:v', 'libx264', '-threads', '1', '-crf', '17', '-pix_fmt', 'yuv420p', f], { stdio: ['pipe', 'inherit', 'inherit'] });
    const done = new Promise(r => ff.on('close', r));
    for (let i = Math.floor(total * k / JOBS); i < Math.floor(total * (k + 1) / JOBS); i++) { const j = await shot(i / FPS, { type: 'jpeg', quality: 95 }); if (!ff.stdin.write(j)) await new Promise(r => ff.stdin.once('drain', r)); }
    ff.stdin.end(); if (await done) throw new Error('ffmpeg'); return f;
  }));
  await b.close();
  fs.writeFileSync(path.join(tmp, 'l.txt'), parts.map(f => `file '${f}'`).join('\n'));
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0', '-i', path.join(tmp, 'l.txt'), '-c', 'copy', v]);
  const own = opt('muzik'), silent = process.argv.includes('--muziksiz'), music = own || path.join(tmp, 'm.wav'), fx = path.join(tmp, 'e.wav');
  if (!own) execFileSync('python3', [path.join(__dirname, 'music.py'), music, cfg.duration]);
  execFileSync('python3', [path.join(__dirname, 'efekt.py'), fx, cfg.duration]);
  const voice = opt('voice'), A = ['-i', v, '-i', music], F = [`[1]volume=${silent ? 0 : own ? 0.3 : voice ? 0.35 : 0.8}[a0]`];
  cfg.sounds.forEach((s, i) => { A.push('-i', path.join(root, RES, 'Audio', s.file + '.wav')); F.push(`[${i + 2}]volume=${s.gain * (voice ? 0.6 : 1)},adelay=${Math.round(s.at * 1000)}:all=1[a${i + 1}]`); });
  let n = cfg.sounds.length + 1; A.push('-i', fx); F.push(`[${n + 1}]volume=0.8[a${n}]`); n++; if (voice) { A.push('-i', voice); F.push(`[${n + 1}]volume=1[a${n}]`); n++; }
  F.push([...Array(n).keys()].map(i => `[a${i}]`).join('') + `amix=inputs=${n}:normalize=0,aresample=48000,loudnorm=I=-15:TP=-1.5,apad[a]`);
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', ...A, '-filter_complex', F.join(';'), '-map', '0:v', '-map', '[a]', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k', '-ar', '48000', '-t', cfg.duration, '-movflags', '+faststart', out], { stdio: 'inherit' });
})();
