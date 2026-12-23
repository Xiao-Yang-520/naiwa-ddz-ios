// GitHub Actions 下载脚本：带浏览器 UA，自动处理站点 slowAES 验证与 302 跳转
const https = require('https');
const fs = require('fs');
const crypto = require('crypto');

const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
let cookie = '';

function getOnce(url) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const headers = { 'User-Agent': UA, 'Accept': '*/*' };
    if (cookie) headers.Cookie = cookie;
    const req = https.get({ hostname: u.hostname, path: u.pathname + u.search, headers, timeout: 90000 }, (res) => {
      const chunks = [];
      res.on('data', (d) => chunks.push(d));
      res.on('end', () => {
        const sc = res.headers['set-cookie'];
        if (sc && sc.length) {
          for (const c of sc) {
            const m = /^(__test=[^;]+)/.exec(c);
            if (m) cookie = m[1];
          }
        }
        resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks), url });
      });
    });
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('timeout')));
  });
}

function solveChallenge(html) {
  const re = /toNumbers\("([0-9a-fA-F]{32})"\)/g;
  const arr = [];
  let m;
  while ((m = re.exec(html)) && arr.length < 3) arr.push(m[1]);
  if (arr.length < 3) throw new Error('challenge parse fail');
  const d = crypto.createDecipheriv('aes-128-cbc', Buffer.from(arr[0], 'hex'), Buffer.from(arr[1], 'hex'));
  d.setAutoPadding(false);
  const out = Buffer.concat([d.update(Buffer.from(arr[2], 'hex')), d.final()]);
  return '__test=' + out.toString('hex');
}

async function download(url, out, hops) {
  const r = await getOnce(url);
  if (r.status >= 300 && r.status < 400 && r.headers.location) {
    if ((hops || 0) > 6) throw new Error('too many redirects');
    const next = new URL(r.headers.location, url).toString();
    return download(next, out, (hops || 0) + 1);
  }
  const text = r.body.length < 9000 ? r.body.toString('utf8') : '';
  if (text.includes('slowAES') && text.includes('toNumbers(')) {
    cookie = solveChallenge(text);
    return download(url, out, (hops || 0) + 1);
  }
  if (r.status !== 200) throw new Error('HTTP ' + r.status + ' ' + url);
  fs.writeFileSync(out, r.body);
  console.log('[dl] saved ' + out + ' (' + r.body.length + ' bytes)');
}

download(process.argv[2], process.argv[3]).catch((e) => {
  console.error('[dl] failed: ' + e.message);
  process.exit(1);
});