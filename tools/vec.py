#!/usr/bin/env python3
# 轻量向量库：CJK 二元组 + 英文词 → 哈希到 512 维，余弦相似度检索。无需外部 API。
import sys, os, json, re, math
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INDEX = os.path.join(ROOT, 'vector', 'index.json')
DIM = 512

def tokens(text):
    text = text.lower()
    out = re.findall(r'[a-z0-9_]+', text)
    cjk = re.findall(r'[\u4e00-\u9fff]', text)
    out += [cjk[i] + cjk[i+1] for i in range(len(cjk)-1)]
    return out

def vec(text):
    v = [0.0] * DIM
    for t in tokens(text):
        h = hash(t) % DIM
        v[h] += 1.0
    n = math.sqrt(sum(x*x for x in v)) or 1.0
    return [x / n for x in v]

def build():
    docs = []
    for sub in ('daily', 'reports', 'docs'):
        d = os.path.join(ROOT, sub)
        if not os.path.isdir(d): continue
        for name in sorted(os.listdir(d)):
            if not name.endswith('.md'): continue
            p = os.path.join(d, name)
            text = open(p, encoding='utf-8', errors='ignore').read()
            docs.append({'path': os.path.join(sub, name), 'text': text[:20000], 'vec': vec(text)})
    os.makedirs(os.path.dirname(INDEX), exist_ok=True)
    json.dump({'dim': DIM, 'docs': docs}, open(INDEX, 'w', encoding='utf-8'), ensure_ascii=False)
    print(f'索引完成：{len(docs)} 篇')

def query(q, k=5):
    data = json.load(open(INDEX, encoding='utf-8'))
    qv = vec(q)
    scored = []
    for d in data['docs']:
        s = sum(a*b for a, b in zip(qv, d['vec']))
        scored.append((s, d))
    scored.sort(key=lambda x: -x[0])
    for s, d in scored[:k]:
        print(f'{s:.3f}  {d["path"]}')
        print('       ' + d['text'][:120].replace('\n', ' '))

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == 'build':
        build()
    elif len(sys.argv) > 2 and sys.argv[1] == 'query':
        query(' '.join(sys.argv[2:]))
    else:
        print('用法: vec.py build | vec.py query <关键词>')
