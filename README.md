# gta6box-progress

项目进度库：每日指标快照、问题清单、向量检索索引、投资人报表。

```
metrics/  每 3 小时自动采集的服务器与设备指标（json）
daily/    每日进度摘要（md，可被向量检索）
reports/  阶段性分析报告
docs/     技术文档、需求文档、复盘
tools/    collect.ps1 / report.ps1 / vec.py
vector/   向量索引（vec.py 生成）
```

## 检索（任何 agent）

```bash
python tools/vec.py query "启动失败"      # 返回最相关的 md 与得分
python tools/vec.py build                  # 新增 md 后重建索引
```

## 约定

- 只追加，不删除历史（历史即审计）
- metrics 由脚本写入，禁止手改
- 所有 md 第一行写标题与日期，便于检索
