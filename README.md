# 拾句 Shiju

小而美的原生 macOS 句子摘抄 App：今日首页、日期溯源、全文搜索、标签分类和本地备份。

**版本 1.1** · [在线演示 ↗](https://xiaolongbao-hihi.github.io/shiju/) · [下载完整原始版本](Shiju_v1.1_macOS.zip) · [详细使用说明](使用说明.md)

## 预览说明

网页是新建的交互演示，展示新建卡片、搜索、日期与标签筛选。它不是原生 App，不读取或同步 Mac 摘抄。原生完整功能请下载 Mac 版。

## 项目结构

`Source/` 为 SwiftUI / AppKit 原生源码；`拾句.app/` 为原始应用包。

`docs/` 为 GitHub Pages 演示；`tools/` 为从原始压缩包展开源码及准备演示的脚本。原始源码和使用说明保留在仓库中。

## 运行

下载并解压后打开 `拾句.app`（Apple Silicon，macOS 13+），或在 `Source/` 运行 `zsh build.command` 从源码构建。原生数据检查：`zsh test.command`。网页演示数据独立保存在当前浏览器中。
