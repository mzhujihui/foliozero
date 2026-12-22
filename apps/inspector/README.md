# RollMorph Protocol Inspector

零后端依赖、零外部 CDN 的纯静态 **AG-UI × A2UI 1.0 协议时间轴回放与实时交互预览台**，可直接部署至 GitHub Pages。

## 本地预览

```bash
# 如更新了 fixtures/ 或 spec/，先同步静态数据模块
pnpm run build:inspector

# 启动任意静态文件服务器预览
python3 -m http.server 4173 --directory apps/inspector
# 访问 http://127.0.0.1:4173
```

## 部署至 GitHub Pages

直接将 `apps/inspector/` 目录作为静态站点发布目录即可，无构建器与运行时依赖。

## 自动化校验

```bash
pnpm run test:inspector
```
