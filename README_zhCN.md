# CogineBind

**通过 Cogine 将快捷键绑定到动作、技能、物品和宏。**

[![CI](https://github.com/garrett-he/CogineBind/actions/workflows/ci.yml/badge.svg)](https://github.com/garrett-he/CogineBind/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72.svg)](https://www.lua.org/manual/5.1/)
[![Interface](https://badgen.net/badge/Interface/WoW/orange)](./CogineBind.toc)

[English](./README.md) · 简体中文

CogineBind 是 [Cogine](https://github.com/garrett-he/Cogine)（魔兽世界插件命令
与自动化框架）的扩展插件。它为 `/cogine` 增加 `bind` 子命令，并提供四个 Lua
API，用于将按键临时覆盖绑定到动作、技能、物品和宏文本。

- **依赖关系**：依赖 Cogine（`CogineBind.toc` 声明 `## Dependencies: Cogine`），
  不使用任何 SavedVariables。
- **支持的 Interface ID**：`120107`、`50504`、`20506`、`11509`、`16001`。

## 安装

1. 先安装 [Cogine](https://github.com/garrett-he/Cogine)。
2. 把 `Cogine` 和 `CogineBind` 两个目录一起放进游戏的 `Interface/AddOns`
   目录，保持文件夹名为 `Cogine` 和 `CogineBind`（不要带 `-main` 后缀）。
3. 重启游戏；如果进游戏前已放好两个目录，也可以执行 `/reload`。

## 使用方法

所有绑定命令都通过 Cogine 的斜杠命令 `/cogine` 执行：

```text
/cogine bind key=E spell="Fireball"
/cogine bind key=F action="CLICK PlayerFrame:LeftButton"
/cogine bind key=1 item=12345
/cogine bind key=M macrotext="/cast [@mouseover] Flash Heal"
```

### 目标优先级

每次 `bind` 都需要一个非空的 `key` 和至少一个目标参数。如果同时传入多个
目标参数，CogineBind 按以下固定优先级选择：

`action > spell > item > macrotext`

优先级按参数是否存在（`~= nil`）判断，而不是按真假值：例如
`action=false spell=Fireball` 会选中 `action` 并由 Lua API 拒绝，而不会
回退到 `spell`。

### 引号与裸值类型转换

Cogine 按 `key=value` 解析参数：

- 含空格或引号的值必须加单引号或双引号（如
  `macrotext="/cast [@mouseover] Flash Heal"`）。引号内不支持反斜杠转义；
  闭合引号后必须紧跟空格或命令末尾。
- 含 `=` 的值也建议加引号以便阅读，尽管裸写 `action=FOO=BAR` 解析器也能接受。
- 参数名只能包含字母、数字和连字符（不能含下划线），所以宏参数名是
  `macrotext`。
- 裸值会自动转换类型：`true` 和 `false` 转为布尔值，`nil` 转为 Lua `nil`
  （因此 `key=nil` 视为缺少 key，`action=nil` 视为未提供 action），整数和小数
  转为数字（`key=1` 传给 Lua API 时是数字 `1`，随后归一化为字符串 `"1"`）。
  如果想把 `true` 保留为字符串，请写成 `"true"`。

命令参数不合法时只会打印警告且不执行任何绑定。精确警告文案见
[docs/API.md](./docs/API.md)。

### 条件（`if=`）与事件队列（`on=`）

Cogine 支持在所有命令（包括 `bind`）上组合 `if=` 和 `on=`：

```text
/cogine bind key=E spell=Fireball if=true
/cogine bind key=Q spell=Frostbolt if='1 == 1'
/cogine bind key=E macrotext="/cast Fireball" on=PLAYER_REGEN_ENABLED
```

- `if=` 接受布尔值（`if=true`、`if=false`）或加引号的表达式（如
  `if='1 == 1'`）；条件为假时本次执行被否决。
- `on=EVENT_NAME` 把命令加入事件队列，在当前会话内**每次**该游戏事件触发时
  都会执行一次。
- 当 `on=` 与 `if=` 同时使用时，`if=` 在**每次事件触发时**才评估，而不是在
  入队时评估。
- 事件队列和覆盖绑定都只存在于内存中：`/reload` 或重启游戏都会清空它们。
  如需重载后自动恢复，请通过外部脚本或其他插件重新下发命令。

### 覆盖绑定、战斗保护与重载清空

- 所有绑定都使用暴雪的覆盖绑定机制并传入 `priority=true`，会临时覆盖普通
  按键绑定，但不会修改你的默认按键设置。
- CogineBind 不持久化绑定。执行 `/reload` 会清空所有覆盖绑定、宏按钮和已排队
  的命令。
- 战斗锁定期间禁止修改受保护绑定。`InCombatLockdown()` 为真时，绑定调用返回
  `false` 并触发 `COGINE_ERROR`（打印错误并更新 `Cogine_GetLastError()`）。
  可以用 `on=PLAYER_REGEN_ENABLED` 排队在脱战时再尝试，或在脱战后重新执行。
- 底层 Lua 函数失败时返回 `false` 并触发 `COGINE_ERROR`。注意：由于命令
  handler 本身没有抛异常，`Cogine_ExecuteString` 此时仍然返回 `true`。

### WoW Forever 与 Midnight 宏绑定兼容性

`macrotext` 绑定不依赖名为宏文本绑定的原生 API，而是创建使用
`SecureActionButtonTemplate` 的安全按钮，设置 `type="macro"` 和 `macrotext`
属性，再通过 `SetOverrideBindingClick` 把按键绑定到点击该按钮。

为兼容 WoW Forever，每个宏按钮都显式调用
`RegisterForClicks("AnyDown", "AnyUp")` 注册按下与松开两种点击边沿，并且不设置
`useOnKeyDown` 属性。这样暴雪的安全点击处理逻辑会自动跟随
`ActionButtonUseKeyDown` CVar：无论“按下时施法”开启还是关闭，宏都恰好执行一次，
**你不需要手动修改任何 CVar**。这也修复了旧版宏按钮实现只注册 `LeftButtonUp`
导致在 Forever 默认 `ActionButtonUseKeyDown=1` 下按下沿被过滤、宏静默失效的问题。

以下客户端原生限制无法由插件绕过：

- 宏文本中的受保护命令（例如施放受保护技能或使用受保护物品）仍受暴雪安全执行
  规则约束，可能被客户端拦截。
- 宏里套宏（在宏文本中再次调用另一个宏）会被客户端宏解析器直接丢弃，不会被
  展开执行。

## Lua API

CogineBind 暴露四个扁平的全局函数，返回值均为严格的布尔值：

```lua
CogineBind_SetActionBinding(key, action)   -- boolean
CogineBind_SetSpellBinding(key, spell)     -- boolean
CogineBind_SetItemBinding(key, item)       -- boolean
CogineBind_SetMacroTextBinding(key, text)  -- boolean
```

`key` 和目标值必须是字符串或数字，数字会用 `tostring` 归一化为字符串。`key`
不能为空或纯空白，目标值不能是空字符串。失败时函数返回 `false` 并触发
`Cogine_RaiseEvent("COGINE_ERROR", ...)`。完整错误触发条件与按钮缓存生命周期
见 [docs/API.md](./docs/API.md)。

示例：

```lua
local ok = CogineBind_SetMacroTextBinding("SHIFT-E", "/cast [@mouseover] Heal")
if not ok then
    -- 错误已通过 COGINE_ERROR 触发并由 Cogine 记录
end
```

如果你的插件要调用这些函数，请在自己的 TOC 中声明加载依赖，确保 Cogine 和
CogineBind 先加载：

```text
## Dependencies: Cogine, CogineBind
```

## 开发说明

- 运行和测试环境为 **Lua 5.1**（`5.1.5`）。使用 `luaver` 切换版本：

  ```text
  luaver use 5.1.5
  luaver use-luarocks 3.11.1
  ```

- 测试按以下顺序查找 Cogine：环境变量 `COGINE_ROOT`、同级目录 `../Cogine`、
  本仓库下的 `Cogine/` 子目录。
- `just` 任务一览：

  | 命令         | 作用                                     |
  | ------------ | ---------------------------------------- |
  | `just`       | 列出可用任务                             |
  | `just lint`  | 运行 `luacheck lib etc spec`             |
  | `just test`  | 运行 `busted` 测试套件                   |
  | `just check` | 依次运行 `lint` 和 `test`                |
  | `just build` | 使用可选工具 `wowpack` 打包              |

- 打包使用 `wowpack` 和 `.pkgmeta` 生成 `CogineBind` 发布目录和压缩包；测试与
  开发文档不会进入发布包。
- 采用 MIT 许可证，详见 [LICENSE](./LICENSE)。
