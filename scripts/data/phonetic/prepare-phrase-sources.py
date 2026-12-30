#!/usr/bin/env python3
"""Offline preparation of reviewed/pinned phrase rows from existing downloaded source assets.

This never copies an unlicensed romanization dictionary. Input exact SHA256 values
are documented in the notices. The canonical reading checks are repeated by the
production builder; only selected, non-disruptive slang is enabled.
"""
import argparse,csv,math,pathlib,re,sqlite3
from collections import defaultdict

HERE=pathlib.Path(__file__).parent
REVIEWED_NEW=set('係咁 睇吓 唔駛 細路仔 細路 以為 係㗎 依啲 哩啲 為咗 係唔係啊 八號風球 哩樣 成為 認為 係因為 我依家 作為 行為 哩度 噉但係 琴晚 盪失路 舖頭 將佢 佢咁 佢呢 我都唔 鐘意 唯一 觀眾 跟住我 重有 呢份 嗰樣 噉所以 我哋而家 我認為 電視台 唯有 另外一個 隻手 秘密 了解 撞到 㗎喎 亦係 噉即係 唔知啊 而家我 揾工 台灣 呢場 都唔好 公眾 富城 細路女 噉樣呢 部電腦 翻嚟 細蚊仔 秘書 你以為 點樣去 入便 其他地方 佢打 睇佢個樣 我打 超級任天堂 佢同我 我淨係 發生咩事 細路哥 剩係 尋晚 呢篇文章 去咗邊度 好唔好啊 個人資料 秘書台 我有啲 為主 咪又係 佢都係 將我 呢架'.split())
REVIEWED_SLANG=set('樓豬 推推推 幫推 跪求 專武 利伸 炒價 普攻 深潛 招技 升技 你問我答 低汁 攻速 忙內 引繼 滿血 滿技 寫故 新手一問 全滅 老鳳 求幫推 出公海 落坑 讚讚 亞服 巨巨 扣血 抽水 躺平 內卷 隊波 謝分享 冇人理 連登仔'.split())
BAN=set('屌撚鳩閪𨳒柒仆妓賤婊畜')
def valid_word(w): return bool(re.fullmatch(r'[\u3400-\u9fff]{2,6}',w)) and not BAN.intersection(w)
def main():
 p=argparse.ArgumentParser();p.add_argument('database',type=pathlib.Path);p.add_argument('keykey',type=pathlib.Path);p.add_argument('slang',type=pathlib.Path);p.add_argument('--output-dir',type=pathlib.Path,default=HERE);args=p.parse_args()
 db=sqlite3.connect(args.database);words=defaultdict(list);chars=defaultdict(set)
 for word,r,priority in db.execute('select word,romanization,priority from entries'):
  words[word].append((priority,r))
  if len(word)==1 and len(r.split())==1:chars[(word,r[:-1])].add(r)
 rows=[]
 for l in args.keykey.read_text().splitlines():
  k,w,b,s=l.split('\t'); bases=b.split('-'); score=float(s)
  if not valid_word(w) or len(bases)!=len(w) or not re.fullmatch('[a-zA-Z]{2,6}',k) or not math.isfinite(score) or score < -5.0:continue
  matches=sorted((p,r) for p,r in words[w] if [i[:-1] for i in r.split()]==bases)
  if matches: reading=matches[0][1]; bucket='existing'
  elif w in REVIEWED_NEW and all(len(chars[(ch,base)])==1 for ch,base in zip(w,bases)):
   reading=' '.join(next(iter(chars[(ch,base)])) for ch,base in zip(w,bases));bucket='reviewed-new'
  else:continue
  rows.append((score,k,w,reading,bucket))
 # Keep a generous but bounded common-phrase sample: maximum 4 per key and 12k total.
 per_key=defaultdict(int);seen=set();existing=[];novel=[]
 for score,k,w,r,bucket in sorted(rows,key=lambda x:(-x[0],x[1],x[2],x[3])):
  if (k,w,r) in seen:continue
  seen.add((k,w,r))
  if bucket=='reviewed-new':novel.append((k,w,r,f'{score:.8g}',bucket));continue
  if per_key[k]>=4 or len(existing)>=12000:continue
  per_key[k]+=1;existing.append((k,w,r,f'{score:.8g}',bucket))
 rows=existing+novel
 (args.output_dir/'keykey-phrases.tsv').write_text('# canonical-onset-key\tword\tverified toned reading\tKeyKey log score\tselection\n'+'\n'.join('\t'.join(x) for x in rows)+'\n')
 bychar=defaultdict(set)
 for (w,_),rs in chars.items():bychar[w].update(rs)
 slang=[]
 for row in csv.DictReader(args.slang.open(encoding='utf-8-sig'),delimiter='\t'):
  w=row['item']; mask=[row[k] for k in ('label_haiku','label_hy4flash','label_deepseek','label_musespark','label_hydrogen') if row[k]]
  if w not in REVIEWED_SLANG or row['type']!='slang' or not valid_word(w) or not mask or any(x not in ('slang','colloquial','phrase','standard') for x in mask):continue
  if words[w]: r=sorted(words[w])[0][1]
  elif all(len(bychar[ch])==1 for ch in w):r=' '.join(next(iter(bychar[ch])) for ch in w)
  else:continue
  n=int(row['lihkg_posts_2016_2022'] or 0);slang.append((w,r,str(n),row['tier']))
 (args.output_dir/'slang-reviewed.tsv').write_text('# word\tverified reading\tLIHKG posts 2016–2022\tevidence tier\n'+'\n'.join('\t'.join(x) for x in sorted(slang))+'\n')
 print(f'KeyKey {len(existing)} existing, {len(novel)} reviewed novel; slang {len(slang)} reviewed')
if __name__=='__main__':main()
