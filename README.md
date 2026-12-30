# Dico

A macOS dictionary for English and French. Point at a word in any app, hold a key, and its entry opens right there.

**No dictionary is included**: Dico reads the MDict files you add and the dictionaries that come with macOS. It is not
made by or affiliated with any dictionary publisher.

- **Point and hold.** ⌘ over an English word, ⌥ over a French one. Where an app doesn't give out its text, Dico reads the
  word off the screen, on your Mac.
- **The right entry.** Inflected forms lead to their word (*mangeons* → *manger*), and an expression opens as a whole
  (*a dime a dozen*).
- **A dictionary window** and a search box in the menu bar, also from Chinese to English or French. Recent and saved words,
  with import and export.
- **Optional AI**, with your own OpenAI or Claude key: what the word means in this sentence. The key is stored only in the
  Keychain, and without one nothing is sent.

## 安装 / 更新

需要 Apple 芯片（M1 或更新）的 Mac，macOS 15 或更高版本。在「终端」里运行这一行（安装和以后更新都是它）：

```bash
curl -fsSL https://raw.githubusercontent.com/yufei-zhou/Dico/main/install.sh | bash
```

不想用终端的话：下载 [Dico.zip](https://github.com/yufei-zhou/Dico/releases/latest/download/Dico.zip)，解压后把 Dico 拖进「应用程序」。这样装的第一次打开会被 macOS 拦下，到「系统设置 → 隐私与安全性」最下面点「仍要打开」。

第一次打开时：

1. 按提示在「系统设置 → 隐私与安全性」里允许 Dico 使用 **辅助功能**，它才能读到鼠标指着的单词。有些 app 不提供文字，第一次在那里取词时还会请求 **屏幕录制**，用来识别屏幕上的字（只在本机识别）。给完权限没反应的话，退出 Dico 再打开一次。
2. 加词典。有 `.mdx` 词典文件的，把它（或装着词典的整个文件夹）拖进词典窗口，放在一起的 `.mdd` 会一并导入。没有的话，按 ⌘, 打开设置，勾选 macOS 自带的英语、法语词典；那里没有列出的，先在系统的「词典」app 的设置里勾上，再重新打开 Dico。

以后更新时，权限、词典和生词本都会保留。

## 怎么用

| 按键 | 作用 |
|---|---|
| 指着单词按住 ⌘ | 查英语 |
| 指着单词按住 ⌥ | 查法语 |
| ⌥Space | 打开词典窗口 |
| 点菜单栏图标 | 快速查词的小框 |
| ⌘↩ | 问 AI |
| ⌘D | 收藏 / 取消收藏 |
| ⌘R | 发音 |
| ⌘E | 在 Merriam-Webster（英语）或 Larousse（法语）网站上查 |
| ⌘[ / ⌘] | 后退 / 前进 |
| ⌘+ / ⌘− | 放大 / 缩小字号 |
| ⌘, | 设置 |
| Esc | 关闭弹窗 |

- 取词和打开窗口的按键都能在设置里换；词典可以拖动排序、改名，分别决定出现在窗口还是弹窗里。
- 导入了带中文释义的词典，就能直接输入中文查英语或法语单词；在别的 app 里选中一个中文词再按取词键也一样，按哪种语言的键就查哪种语言。
- 菜单栏图标上点右键可以暂停取词（Pause Word Capture）。
- 想让 Dico 随登录自动打开，在设置里打开 Open at login。
- 生词本在菜单 File 里导入和导出（CSV、文本，或 merriam-webster.com 保存下来的 Saved Words 网页）。
- 不想在程序坞里看到它：关掉设置里的「Show in Dock」。这时屏幕顶部没有 Dico 自己的菜单，⌘Tab 里也没有它（macOS 的规定）；快捷键照常，导入和导出在菜单栏图标的右键菜单里。程序坞的「最近使用的应用」里可能还留着它的图标，拖出去即可。

## AI（可选）

在设置的 API key 一栏粘贴自己的 key：OpenAI 的用 GPT，以英文解释；Anthropic 的用 Claude，以中文解释。费用由你自己的 API 账号承担。

填了 key 之后，这些时候会把单词和它所在的句子，或者你选中、输入的文字发给 AI：

- 按 ⌘↩ 或点 Ask AI；
- 取词时，指着的单词或选中的文字在词典里查不到；用 Claude 时，还有词典里没有中文释义的词；
- 输入后按回车，词典里查不到。

问过的问题会记住答案，再遇到时直接显示，不再发送。觉得答案不对，对着已经显示的答案再按一次 ⌘↩（或再点一次 Ask AI），会重新问一次，新的答案替换原来的。（在句子里取的词，第一次按 ⌘↩ 问的是它在这句话里的意思。）

没有填 key 就什么都不发。除了 AI，Dico 只在播放某些词典里的在线录音（维基共享资源）时联网，没有统计，也没有遥测。

更新后第一次用到 key 时，系统可能要求输入电脑密码来读取钥匙串，输入后点「始终允许」即可。

## 卸载

先在设置里关掉「Open at login」并退出 Dico，再运行：

```bash
rm -rf /Applications/Dico.app ~/Applications/Dico.app
```

词典索引、生词本和查词记录在 `~/Library/Application Support/Dico`，API key 在「钥匙串访问」里，名称是 local.dico.Dico，需要的话可以一并删除。

## Build

```bash
./scripts/build-app.sh      # build.noindex/Dico.app
```

Requires Xcode and a Mac with Apple silicon. The Swift package is still called `Mot`, the app's first name; `motctl` is its
command-line tool for looking into dictionaries. [Speex and Ogg](https://xiph.org) (BSD licence) are bundled in
`Vendor/xiph/` under their own licences.
