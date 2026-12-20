# c3treesitter

用 C3 原生重写的 tree-sitter 运行时核心库：词法分析、LR 解析、语法树、节点 API、游标，
外加查询引擎、增量解析、外部扫描器、输入回调与多分支冲突求解。

运行时本身 100% 是 C3 代码，只把官方生成的语法产物（C 侧 parser.c）当作外部 grammar
按 ABI 绑定驱动；构建与测试脚本使用 nushell 驱动 c3c CLI。

项目自带 JSON grammar 的 **ABI 15** 产物，可直接用来解析 JSON。注意：上游 tree-sitter-json
仓库自身仍停留在 ABI 14（最新 tag v0.24.8），这里的 grammar 是用
`tree-sitter generate --abi 15` 重新生成的，详见「ABI 说明」。

## 环境要求

| 组件 | 版本 | 说明 |
|---|---|---|
| c3c | 0.8.7 | 编译器，默认取 `C:\Users\<user>\.c3\c3c.exe` |
| nushell | 0.117+ | 脚本层，可通过 `C3C` 环境变量指定编译器路径 |
| 依赖 | 无 | 只用 C3 标准库（`std::core::mem`、`std::core::dstring`、`std::collections::list`、`std::core::string`） |
| 平台 | Windows x64 | 已在 MSVC SDK 下验证 |

`C3C` 环境变量优先级最高，其次是 `PATH` 上的 `c3c`，最后回退到用户目录下的默认安装。

## 目录结构

```
c3treesitter/
├── project.json              # 六个 target：静态库 / 源库 / 测试 / demo / ABI 探针 / 基准
├── src/
│   ├── ts_abi.c3             # module ts_abi：TSLanguage / TSLexer 的二进制布局镜像
│   ├── ts_language.c3        # module ts_language：解析表、动作、别名、字段映射的读取
│   ├── ts_lexer.c3           # module ts_lexer：词法器、TSLexer 回调、分块输入
│   ├── ts_subtree.c3         # module ts_subtree：语法树节点的值类型定义
│   ├── ts_tree.c3            # module ts_tree：语法树、扁平节点表、树编辑
│   ├── ts_parser.c3          # module ts_parser：LR 主循环、归约、错误恢复、冲突求解
│   ├── ts_node.c3            # module ts_node：节点 API（子节点、字段、兄弟、S 表达式）
│   ├── ts_cursor.c3          # module ts_cursor：树游标
│   ├── ts_query.c3           # module ts_query：查询语言的解析与查询对象
│   ├── ts_query_cursor.c3    # module ts_query_cursor：查询游标与匹配
│   ├── ts_regex.c3           # module ts_regex：正则引擎（#match? 用它）
│   ├── ts_changed_ranges.c3  # module ts_changed_ranges：两棵树的差异区间
│   └── ts.c3                 # module ts：对外统一入口
├── examples/
│   ├── demo.c3               # 演示程序：打印 S 表达式、节点树与游标遍历
│   ├── probe_abi.c3          # ABI 探针：打印 grammar 表的常量做校验
│   ├── bench.c3              # 基准：造一棵大树，量解析与查询的耗时
│   └── consumer/             # 以 .c3l 源库方式消费本库的验证程序
├── test/
│   ├── test_ts.c3            # 解析、节点、游标、ABI 15 的测试
│   ├── test_query.c3         # 查询引擎的测试
│   ├── test_ext.c3           # 外部扫描器的测试
│   ├── test_input.c3         # 输入回调的测试
│   ├── test_incremental.c3   # 增量解析的测试
│   ├── test_amb.c3           # 冲突求解的测试
│   ├── test_deep.c3          # 深树 / 宽树的回归测试（两万层的数组）
│   ├── test_changed_ranges.c3 # 改动区间的测试
│   ├── test_node_api.c3       # 按位置找节点的测试
│   ├── test_limits.c3         # 解析器时间与操作数上限的测试
│   ├── test_regex.c3          # 正则引擎的测试
│   └── fixtures/             # 两个测试用 grammar（带外部扫描器的、带冲突的）
├── vendor/tree-sitter-json/  # ABI 15 的 JSON grammar（C 侧产物，由 tree-sitter CLI 生成）
└── scripts/
    ├── c3treesitter.nu       # 统一入口：build / test / clean / fmt / package / doc / demo / all
    └── lib/c3treesitter.nu   # 共享辅助函数
```

## 快速开始

```bash
# 一键：清理 → 构建 → 测试 → 打包校验 → 运行 demo
nu scripts/c3treesitter.nu -- all

# 只构建
nu scripts/c3treesitter.nu -- build

# 只跑单元测试
nu scripts/c3treesitter.nu -- test

# 检查/修复代码风格（4 空格缩进转 Tab）
nu scripts/c3treesitter.nu -- fmt --fix
```

## API 概览

库里的每个对象都是**值类型**：用 `init` 准备，用 `release` 归还，调用方通常直接
`defer` 掉。所有「没有结果」的查询都返回**可选类型**，用 `if (try ...)` 取值。

```c3
module app;

import std::core::string;
import std::io;
import ts;

fn void main()
{
	// grammar 是值，没有生命周期，也不需要 delete
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	if (try ts::Tree tree = parser.parse("{\"a\": [1, 2]}"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);

		// S 表达式是一个 DString，调用方用 defer 释放
		ts::DString sexp = ts::node_sexp(root);
		defer sexp.free();
		io::printfn("%s", (String)sexp.str_view());

		// 查询：模式用一次，匹配用游标
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts::Query query = ts::query_new(ts::json_language(), "(pair key: (string) @key)", &error_offset, &error_type))
		{
			defer ts::query_release(&query);
			ts::QueryCursor cursor = ts::query_cursor_new();
			defer ts::query_cursor_release(&cursor);
			ts::query_cursor_exec(&cursor, &query, root);
			ts::QueryMatch match;
			while (ts::query_cursor_next_match(&cursor, &match))
			{
				io::printfn("pattern %d has %d captures", (int)match.pattern_index, (int)match.capture_count);
			}
		}
	}
}
```

主要入口：

| 函数 | 说明 |
|---|---|
| `ts::json_language()` | 取项目自带的 JSON grammar，返回一个值 |
| `ts::language_from_raw(raw)` | 用自己生成的 grammar（多语言分发） |
| `ts::parser_init(parser, language)` / `ts::parser_release(parser)` | 解析器生命周期 |
| `ts::parser_parse_string(parser, source)` | 解析一段 UTF-8 文本，返回 `Tree?` |
| `ts::parser_parse_input(parser, input)` | 用回调分块取文本解析，返回 `Tree?` |
| `ts::parser_parse_with_old_tree(parser, old_tree, source)` | 改过之后重解析，复用没变的 token |
| `ts::parser_reset(parser)` / `ts::parser_set_language(parser, language)` | 重置解析器 / 更换 grammar |
| `ts::tree_root_node(tree)` / `ts::tree_release(tree)` | 语法树与根节点 |
| `ts::tree_edit(tree, edit, source)` | 告诉树文本改了，范围会跟着移动 |
| `ts::tree_get_changed_ranges(old_tree, new_tree)` | 两棵树不一致的字节区间，返回 `List{Range}`（调用方拥有） |
| `ts::parser_set_timeout_micros(parser, micros)` | 限制单次解析的耗时，0 表示不限 |
| `ts::parser_set_operation_limit(parser, limit)` | 限制单次解析的操作数，0 表示不限 |
| `ts::parser_did_time_out(parser)` / `ts::parser_did_hit_operation_limit(parser)` | 上一次解析是不是因超时 / 超操作数而放弃 |
| `ts::node_type / node_start_byte / node_end_byte / node_start_point / node_end_point` | 节点位置与类型（`node_type` 返回 `String?`） |
| `ts::node_child / node_named_child / node_child_count / node_named_child_count` | 子节点（匿名节点也在内），返回 `Node?` |
| `ts::node_field_name_for_child(node, index)` | 子节点的字段名，例如 key、value，返回 `String?` |
| `ts::node_parent / node_next_sibling / node_prev_sibling` | 父节点与兄弟节点，返回 `Node?` |
| `ts::node_sexp(node)` / `ts::node_sexp_all(node)` | S 表达式，返回 `DString` |
| `ts::node_has_error(node)` / `ts::tree_has_error(tree)` | 节点或整棵树里是否有错误 |
| `ts::node_is_missing(node)` | 节点是不是缺失的 token |
| `ts::node_descendant_count(node)` / `ts::node_named_descendant_count(node)` | 可见 / 命名后代数量 |
| `ts::node_descendant_for_byte_range(node, start, end)` | 按字节区间找最小覆盖节点 |
| `ts::node_named_descendant_for_byte_range(node, start, end)` | 按字节区间找最小覆盖的命名节点 |
| `ts::node_descendant_for_point_range(node, start, end)` | 按行列区间找最小覆盖节点 |
| `ts::node_named_descendant_for_point_range(node, start, end)` | 按行列区间找最小覆盖的命名节点 |
| `ts::node_first_child_for_byte(node, byte)` | 第一个在给定字节处或之后的子节点 |
| `ts::node_first_named_child_for_byte(node, byte)` | 第一个在给定字节处或之后的命名子节点 |
| `ts::node_is_named / node_is_missing / node_is_error / node_is_extra` | 节点是不是具名 / 缺失 / 错误 / 额外节点 |
| `ts::node_grammar_symbol(node)` / `ts::node_grammar_type(node)` | 不带生产式别名的符号与名字 |
| `ts::node_eq(a, b)` | 两个句柄是否指向同一个节点 |
| `ts::cursor_init(cursor, tree)` / `ts::cursor_release(cursor)` | 游标生命周期 |
| `ts::cursor_goto_first_child / goto_next_sibling / goto_parent / goto_first_child_for_byte` | 游标遍历 |
| `ts::cursor_current_node(cursor)` / `ts::cursor_current_field_name(cursor)` | 游标当前位置与所在字段 |
| `ts::language_abi_version / symbol_count / token_count / state_count / field_count` | grammar 表的规模 |
| `ts::language_alias_count / large_state_count / production_id_count` | 别名、大状态与产生式数量 |
| `ts::language_symbol_name(language, symbol)` | 符号名，返回 `String?`（文本归 grammar 所有，不要释放） |
| `ts::language_symbol_for_name(language, name, is_named)` | 按名字找符号，返回 `ushort?` |
| `ts::language_field_id_for_name(language, name)` | 按名字找字段编号，返回 `ushort?` |
| `ts::language_symbol_type(language, symbol)` | 符号种类：regular / anonymous / supertype / auxiliary |
| `ts::language_name / language_metadata / language_supertypes / language_subtypes` | ABI 15 新增：名字、语义版本、supertype 表 |
| `ts::language_is_reserved_word(language, state, symbol)` | 某状态下的符号是不是保留字 |
| `ts::query_new(language, source, error_offset, error_type)` | 解析查询模式，返回 `Query?` |
| `ts::query_release / query_pattern_count / query_capture_count` | 查询的生命周期与规模 |
| `ts::query_capture_name_for_id / query_string_value_for_id` | 捕获名与字符串表 |
| `ts::query_predicates_for_pattern(query, index)` | 某个 pattern 的谓词，调用方可以自己求值 |
| `ts::query_disable_pattern / query_disable_capture / query_enable_capture` | 关掉某个 pattern 或捕获 |
| `ts::query_cursor_new / query_cursor_release` | 查询游标的生命周期 |
| `ts::query_cursor_exec(cursor, query, node)` | 让游标在一个节点下面跑查询 |
| `ts::query_cursor_next_match / next_capture` | 逐个取匹配 / 捕获 |
| `ts::query_cursor_set_match_limit / did_exceed_match_limit` | 匹配数上限 |
| `ts::query_cursor_set_byte_range / set_point_range` | 只在某段文本里匹配 |

> 约定：`ts::node_type`、`ts::language_symbol_name` 这类返回的 `String` 是 grammar 静态表里的
> **视图**，不要调用 `String.free`；而 `ts::node_sexp` 返回的 `DString` 是**调用方拥有**的，
> 需要 `defer sexp.free();`。

## 运行时是怎么工作的

1. **ABI 绑定**：`ts_abi` 用 C3 结构体逐字段镜像 C 侧 `TSLanguage` / `TSLexer` 的布局。
   `TSLexer` 必须与 C 结构体同序同宽，`Lexer` 的首成员是 `TsLexer data`，这样 grammar
   回调拿到的指针可以直接还原成 `Lexer*`。
2. **词法分析**：grammar 的 `lex_fn` 通过 `TSLexer` 回调驱动 C3 词法器，C3 侧负责
   UTF-8 解码、行列位置、token 边界（`mark_end`）与空白跳过（`advance(..., skip)`）。
   文本可以整块给出，也可以由回调分块给出，词法器按需取数。
3. **外部扫描器**：状态允许外部 token 时，解析器先调 grammar 的外部扫描器
   （`create` / `scan` / `serialize` / `deserialize`），扫描器不认领时再交给生成的词法器。
   扫描器的状态跟着 token 一起存在树里。
4. **解析**：`ts_parser` 维护一个 (节点下标, 状态) 栈，按 `ts_language` 解出的动作做
   shift / reduce / accept，reduce 时把栈顶若干棵子树收成父节点，尾部 extra token
   会被剥离后重新压栈。
5. **冲突求解**：一个状态给出多个动作时，grammar 就是有歧义的。解析器把每条分支都
   走一遍，按「有没有错误 → 可见节点数」择优，跟上游的版本栈思路一致，只是这里是
   依次回溯而不是并行推进。没有冲突时**只跑一遍**就返回，不会为了择优再跑一次。
   错误代价只区分「有错 / 无错」，节点数直接读根节点上现成的计数，两项都是 O(1)。
6. **错误恢复**：token 用不上时，解析器先试着归约，再试着**插入缺失 token**：找一个
   当前状态能 shift、shift 之后 lookahead 能归约的 token，把它作为零宽度的 MISSING
   节点放进树里（上游也是这么做）。
7. **扁平节点表**：整棵树的所有节点都放在 `Tree.nodes`（`List{Subtree}`）里，
   父节点记录的是子节点在表中的下标；`Tree.links`（`List{sz}`）存放每个节点的子节点下标区间。
   因此建树过程里一次 `malloc` 都没有，节点是普通值，释放树只要 `List.free()` 两次。
8. **可见子节点**：`ts_tree` 按 tree-sitter 的规则统计可见子节点数——符号的
   visible/named 元数据、生产式的 alias 序列、隐藏节点的孩子内联展开、extra 不占结构位。
   与上游一致，**匿名 token（`{`、`,`、`]`）也算可见子节点**，所以
   `node_child_count` 会把它们算进去；`node_named_child_count` 只算具名节点。
9. **节点 API**：`ts_node` 用父下标回溯实现 parent / sibling，用生产式的字段映射
   实现 `field_name_for_child`，S 表达式与 C 运行时同形。
10. **增量解析**：`tree_edit` 把改动前后移整棵树的范围，标出被改到的节点；
    `parser_parse_with_old_tree` 重解析时，没被改到的 token 直接复用，不再重新扫描。
11. **解析器的上限**：解析器可以带一个时间上限和一个操作数上限，撞到上限时解析放弃、
    返回空可选，`parser_did_time_out` 与 `parser_did_hit_operation_limit` 告诉调用方
    是哪一种。时间每 256 次操作才读一次时钟，不给时钟添负担。
12. **改了哪些地方**：`tree_get_changed_ranges` 把改过的旧树与重新解析出来的新树并排走一遍，
    找出结构不一致的字节区间——没动过的部分不会被报出来。走的是可见节点，
    隐藏节点的孩子内联展开后再比较。
13. **正则**：查询里的 `#match?` 用的是自带的正则引擎，它把模式编成一串指令，
    再用带回溯的机器跑，捕获组用 SAVE 指令记位置；搜索语义（模式只要在文本某处
    匹配上就算），带步数上限，坏模式在编译阶段就被拒绝。
14. **深树不爆栈**：JSON 的 `repeat` 会编译成一条左倾的隐藏 aux 链，链长等于元素个数，
    两万层的数组就是两万个链接。运行时里所有会顺着树往下走的遍历（S 表达式写出、
    父/兄弟节点查找、`tree_edit`、查询游标）都改成了**显式栈**的迭代版，
    树再深也不会用光机器的栈。词法器也把行列位置做成了增量缓存，不会每扫一个
    token 就从文本开头重算一遍。

## 与上游 tree-sitter 的差异（已文档化的限制）

实现了：词法分析、LR 解析、语法树、节点 API、游标、extra token（注释）、字段名、
别名、S 表达式、错误恢复、错误标记（`has_error`）、后代计数、按字节区间定位节点、
**缺失 token（MISSING 节点）**、**外部扫描器**、**输入回调（UTF-8）**、
**查询引擎**、**增量解析**、**多分支冲突求解**、**多个 grammar 并存**。

没有实现（有意省略）：

- **UTF-16 与自定义解码**：`TSInput` 只支持 UTF-8，其它编码会被拒绝；
- **WASM 绑定**：这是运行时的部署形态而不是运行时功能，需要 wasm 工具链与 JS 胶水层；
- **完整的谓词集合**：查询游标自己算 `#eq?` / `#not-eq?` / `#any-of?` / `#not-any-of?`
  与 `#match?`，别的谓词只解析不求值，交给调用方；
- **并行的版本栈**：上游同时推进多个解析版本，这里是依次回溯各分支再择优，
  结果一致但分支多时更慢；
- **子树级的增量复用**：增量解析复用的是 token 级，不是整棵子树级；
- **外部扫描器状态的精确回退**：扫描器的状态随 token 存在树里，回退到某个栈帧时取的是
  最近的外部 token 的状态，与上游的逐帧快照有细微差别；
- **正则的范围**：`#match?` 用的是自带的正则引擎（`src/ts_regex.c3`），它按**字节**工作，
  支持 `.` `*` `+` `?` `{n,m}` `[...]` `^` `# c3treesitter

用 C3 原生重写的 tree-sitter 运行时核心库：词法分析、LR 解析、语法树、节点 API、游标，
外加查询引擎、增量解析、外部扫描器、输入回调与多分支冲突求解。

运行时本身 100% 是 C3 代码，只把官方生成的语法产物（C 侧 parser.c）当作外部 grammar
按 ABI 绑定驱动；构建与测试脚本使用 nushell 驱动 c3c CLI。

项目自带 JSON grammar 的 **ABI 15** 产物，可直接用来解析 JSON。注意：上游 tree-sitter-json
仓库自身仍停留在 ABI 14（最新 tag v0.24.8），这里的 grammar 是用
`tree-sitter generate --abi 15` 重新生成的，详见「ABI 说明」。

## 环境要求

| 组件 | 版本 | 说明 |
|---|---|---|
| c3c | 0.8.7 | 编译器，默认取 `C:\Users\<user>\.c3\c3c.exe` |
| nushell | 0.117+ | 脚本层，可通过 `C3C` 环境变量指定编译器路径 |
| 依赖 | 无 | 只用 C3 标准库（`std::core::mem`、`std::core::dstring`、`std::collections::list`、`std::core::string`） |
| 平台 | Windows x64 | 已在 MSVC SDK 下验证 |

`C3C` 环境变量优先级最高，其次是 `PATH` 上的 `c3c`，最后回退到用户目录下的默认安装。

## 目录结构

```
c3treesitter/
├── project.json              # 六个 target：静态库 / 源库 / 测试 / demo / ABI 探针 / 基准
├── src/
│   ├── ts_abi.c3             # module ts_abi：TSLanguage / TSLexer 的二进制布局镜像
│   ├── ts_language.c3        # module ts_language：解析表、动作、别名、字段映射的读取
│   ├── ts_lexer.c3           # module ts_lexer：词法器、TSLexer 回调、分块输入
│   ├── ts_subtree.c3         # module ts_subtree：语法树节点的值类型定义
│   ├── ts_tree.c3            # module ts_tree：语法树、扁平节点表、树编辑
│   ├── ts_parser.c3          # module ts_parser：LR 主循环、归约、错误恢复、冲突求解
│   ├── ts_node.c3            # module ts_node：节点 API（子节点、字段、兄弟、S 表达式）
│   ├── ts_cursor.c3          # module ts_cursor：树游标
│   ├── ts_query.c3           # module ts_query：查询语言的解析与查询对象
│   ├── ts_query_cursor.c3    # module ts_query_cursor：查询游标与匹配
│   ├── ts_regex.c3           # module ts_regex：正则引擎（#match? 用它）
│   ├── ts_changed_ranges.c3  # module ts_changed_ranges：两棵树的差异区间
│   └── ts.c3                 # module ts：对外统一入口
├── examples/
│   ├── demo.c3               # 演示程序：打印 S 表达式、节点树与游标遍历
│   ├── probe_abi.c3          # ABI 探针：打印 grammar 表的常量做校验
│   ├── bench.c3              # 基准：造一棵大树，量解析与查询的耗时
│   └── consumer/             # 以 .c3l 源库方式消费本库的验证程序
├── test/
│   ├── test_ts.c3            # 解析、节点、游标、ABI 15 的测试
│   ├── test_query.c3         # 查询引擎的测试
│   ├── test_ext.c3           # 外部扫描器的测试
│   ├── test_input.c3         # 输入回调的测试
│   ├── test_incremental.c3   # 增量解析的测试
│   ├── test_amb.c3           # 冲突求解的测试
│   ├── test_deep.c3          # 深树 / 宽树的回归测试（两万层的数组）
│   ├── test_changed_ranges.c3 # 改动区间的测试
│   ├── test_node_api.c3       # 按位置找节点的测试
│   ├── test_limits.c3         # 解析器时间与操作数上限的测试
│   └── fixtures/             # 两个测试用 grammar（带外部扫描器的、带冲突的）
├── vendor/tree-sitter-json/  # ABI 15 的 JSON grammar（C 侧产物，由 tree-sitter CLI 生成）
└── scripts/
    ├── c3treesitter.nu       # 统一入口：build / test / clean / fmt / package / doc / demo / all
    └── lib/c3treesitter.nu   # 共享辅助函数
```

## 快速开始

```bash
# 一键：清理 → 构建 → 测试 → 打包校验 → 运行 demo
nu scripts/c3treesitter.nu -- all

# 只构建
nu scripts/c3treesitter.nu -- build

# 只跑单元测试
nu scripts/c3treesitter.nu -- test

# 检查/修复代码风格（4 空格缩进转 Tab）
nu scripts/c3treesitter.nu -- fmt --fix
```

## API 概览

库里的每个对象都是**值类型**：用 `init` 准备，用 `release` 归还，调用方通常直接
`defer` 掉。所有「没有结果」的查询都返回**可选类型**，用 `if (try ...)` 取值。

```c3
module app;

import std::core::string;
import std::io;
import ts;

fn void main()
{
	// grammar 是值，没有生命周期，也不需要 delete
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	if (try ts::Tree tree = parser.parse("{\"a\": [1, 2]}"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);

		// S 表达式是一个 DString，调用方用 defer 释放
		ts::DString sexp = ts::node_sexp(root);
		defer sexp.free();
		io::printfn("%s", (String)sexp.str_view());

		// 查询：模式用一次，匹配用游标
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts::Query query = ts::query_new(ts::json_language(), "(pair key: (string) @key)", &error_offset, &error_type))
		{
			defer ts::query_release(&query);
			ts::QueryCursor cursor = ts::query_cursor_new();
			defer ts::query_cursor_release(&cursor);
			ts::query_cursor_exec(&cursor, &query, root);
			ts::QueryMatch match;
			while (ts::query_cursor_next_match(&cursor, &match))
			{
				io::printfn("pattern %d has %d captures", (int)match.pattern_index, (int)match.capture_count);
			}
		}
	}
}
```

主要入口：

| 函数 | 说明 |
|---|---|
| `ts::json_language()` | 取项目自带的 JSON grammar，返回一个值 |
| `ts::language_from_raw(raw)` | 用自己生成的 grammar（多语言分发） |
| `ts::parser_init(parser, language)` / `ts::parser_release(parser)` | 解析器生命周期 |
| `ts::parser_parse_string(parser, source)` | 解析一段 UTF-8 文本，返回 `Tree?` |
| `ts::parser_parse_input(parser, input)` | 用回调分块取文本解析，返回 `Tree?` |
| `ts::parser_parse_with_old_tree(parser, old_tree, source)` | 改过之后重解析，复用没变的 token |
| `ts::parser_reset(parser)` / `ts::parser_set_language(parser, language)` | 重置解析器 / 更换 grammar |
| `ts::tree_root_node(tree)` / `ts::tree_release(tree)` | 语法树与根节点 |
| `ts::tree_edit(tree, edit, source)` | 告诉树文本改了，范围会跟着移动 |
| `ts::tree_get_changed_ranges(old_tree, new_tree)` | 两棵树不一致的字节区间，返回 `List{Range}`（调用方拥有） |
| `ts::parser_set_timeout_micros(parser, micros)` | 限制单次解析的耗时，0 表示不限 |
| `ts::parser_set_operation_limit(parser, limit)` | 限制单次解析的操作数，0 表示不限 |
| `ts::parser_did_time_out(parser)` / `ts::parser_did_hit_operation_limit(parser)` | 上一次解析是不是因超时 / 超操作数而放弃 |
| `ts::node_type / node_start_byte / node_end_byte / node_start_point / node_end_point` | 节点位置与类型（`node_type` 返回 `String?`） |
| `ts::node_child / node_named_child / node_child_count / node_named_child_count` | 子节点（匿名节点也在内），返回 `Node?` |
| `ts::node_field_name_for_child(node, index)` | 子节点的字段名，例如 key、value，返回 `String?` |
| `ts::node_parent / node_next_sibling / node_prev_sibling` | 父节点与兄弟节点，返回 `Node?` |
| `ts::node_sexp(node)` / `ts::node_sexp_all(node)` | S 表达式，返回 `DString` |
| `ts::node_has_error(node)` / `ts::tree_has_error(tree)` | 节点或整棵树里是否有错误 |
| `ts::node_is_missing(node)` | 节点是不是缺失的 token |
| `ts::node_descendant_count(node)` / `ts::node_named_descendant_count(node)` | 可见 / 命名后代数量 |
| `ts::node_descendant_for_byte_range(node, start, end)` | 按字节区间找最小覆盖节点 |
| `ts::node_named_descendant_for_byte_range(node, start, end)` | 按字节区间找最小覆盖的命名节点 |
| `ts::node_descendant_for_point_range(node, start, end)` | 按行列区间找最小覆盖节点 |
| `ts::node_named_descendant_for_point_range(node, start, end)` | 按行列区间找最小覆盖的命名节点 |
| `ts::node_first_child_for_byte(node, byte)` | 第一个在给定字节处或之后的子节点 |
| `ts::node_first_named_child_for_byte(node, byte)` | 第一个在给定字节处或之后的命名子节点 |
| `ts::node_is_named / node_is_missing / node_is_error / node_is_extra` | 节点是不是具名 / 缺失 / 错误 / 额外节点 |
| `ts::node_grammar_symbol(node)` / `ts::node_grammar_type(node)` | 不带生产式别名的符号与名字 |
| `ts::node_eq(a, b)` | 两个句柄是否指向同一个节点 |
| `ts::cursor_init(cursor, tree)` / `ts::cursor_release(cursor)` | 游标生命周期 |
| `ts::cursor_goto_first_child / goto_next_sibling / goto_parent / goto_first_child_for_byte` | 游标遍历 |
| `ts::cursor_current_node(cursor)` / `ts::cursor_current_field_name(cursor)` | 游标当前位置与所在字段 |
| `ts::language_abi_version / symbol_count / token_count / state_count / field_count` | grammar 表的规模 |
| `ts::language_alias_count / large_state_count / production_id_count` | 别名、大状态与产生式数量 |
| `ts::language_symbol_name(language, symbol)` | 符号名，返回 `String?`（文本归 grammar 所有，不要释放） |
| `ts::language_symbol_for_name(language, name, is_named)` | 按名字找符号，返回 `ushort?` |
| `ts::language_field_id_for_name(language, name)` | 按名字找字段编号，返回 `ushort?` |
| `ts::language_symbol_type(language, symbol)` | 符号种类：regular / anonymous / supertype / auxiliary |
| `ts::language_name / language_metadata / language_supertypes / language_subtypes` | ABI 15 新增：名字、语义版本、supertype 表 |
| `ts::language_is_reserved_word(language, state, symbol)` | 某状态下的符号是不是保留字 |
| `ts::query_new(language, source, error_offset, error_type)` | 解析查询模式，返回 `Query?` |
| `ts::query_release / query_pattern_count / query_capture_count` | 查询的生命周期与规模 |
| `ts::query_capture_name_for_id / query_string_value_for_id` | 捕获名与字符串表 |
| `ts::query_predicates_for_pattern(query, index)` | 某个 pattern 的谓词，调用方可以自己求值 |
| `ts::query_disable_pattern / query_disable_capture / query_enable_capture` | 关掉某个 pattern 或捕获 |
| `ts::query_cursor_new / query_cursor_release` | 查询游标的生命周期 |
| `ts::query_cursor_exec(cursor, query, node)` | 让游标在一个节点下面跑查询 |
| `ts::query_cursor_next_match / next_capture` | 逐个取匹配 / 捕获 |
| `ts::query_cursor_set_match_limit / did_exceed_match_limit` | 匹配数上限 |
| `ts::query_cursor_set_byte_range / set_point_range` | 只在某段文本里匹配 |

> 约定：`ts::node_type`、`ts::language_symbol_name` 这类返回的 `String` 是 grammar 静态表里的
> **视图**，不要调用 `String.free`；而 `ts::node_sexp` 返回的 `DString` 是**调用方拥有**的，
> 需要 `defer sexp.free();`。

## 运行时是怎么工作的

1. **ABI 绑定**：`ts_abi` 用 C3 结构体逐字段镜像 C 侧 `TSLanguage` / `TSLexer` 的布局。
   `TSLexer` 必须与 C 结构体同序同宽，`Lexer` 的首成员是 `TsLexer data`，这样 grammar
   回调拿到的指针可以直接还原成 `Lexer*`。
2. **词法分析**：grammar 的 `lex_fn` 通过 `TSLexer` 回调驱动 C3 词法器，C3 侧负责
   UTF-8 解码、行列位置、token 边界（`mark_end`）与空白跳过（`advance(..., skip)`）。
   文本可以整块给出，也可以由回调分块给出，词法器按需取数。
3. **外部扫描器**：状态允许外部 token 时，解析器先调 grammar 的外部扫描器
   （`create` / `scan` / `serialize` / `deserialize`），扫描器不认领时再交给生成的词法器。
   扫描器的状态跟着 token 一起存在树里。
4. **解析**：`ts_parser` 维护一个 (节点下标, 状态) 栈，按 `ts_language` 解出的动作做
   shift / reduce / accept，reduce 时把栈顶若干棵子树收成父节点，尾部 extra token
   会被剥离后重新压栈。
5. **冲突求解**：一个状态给出多个动作时，grammar 就是有歧义的。解析器把每条分支都
   走一遍，按「有没有错误 → 可见节点数」择优，跟上游的版本栈思路一致，只是这里是
   依次回溯而不是并行推进。没有冲突时**只跑一遍**就返回，不会为了择优再跑一次。
   错误代价只区分「有错 / 无错」，节点数直接读根节点上现成的计数，两项都是 O(1)。
6. **错误恢复**：token 用不上时，解析器先试着归约，再试着**插入缺失 token**：找一个
   当前状态能 shift、shift 之后 lookahead 能归约的 token，把它作为零宽度的 MISSING
   节点放进树里（上游也是这么做）。
7. **扁平节点表**：整棵树的所有节点都放在 `Tree.nodes`（`List{Subtree}`）里，
   父节点记录的是子节点在表中的下标；`Tree.links`（`List{sz}`）存放每个节点的子节点下标区间。
   因此建树过程里一次 `malloc` 都没有，节点是普通值，释放树只要 `List.free()` 两次。
8. **可见子节点**：`ts_tree` 按 tree-sitter 的规则统计可见子节点数——符号的
   visible/named 元数据、生产式的 alias 序列、隐藏节点的孩子内联展开、extra 不占结构位。
   与上游一致，**匿名 token（`{`、`,`、`]`）也算可见子节点**，所以
   `node_child_count` 会把它们算进去；`node_named_child_count` 只算具名节点。
9. **节点 API**：`ts_node` 用父下标回溯实现 parent / sibling，用生产式的字段映射
   实现 `field_name_for_child`，S 表达式与 C 运行时同形。
10. **增量解析**：`tree_edit` 把改动前后移整棵树的范围，标出被改到的节点；
    `parser_parse_with_old_tree` 重解析时，没被改到的 token 直接复用，不再重新扫描。
11. **解析器的上限**：解析器可以带一个时间上限和一个操作数上限，撞到上限时解析放弃、
    返回空可选，`parser_did_time_out` 与 `parser_did_hit_operation_limit` 告诉调用方
    是哪一种。时间每 256 次操作才读一次时钟，不给时钟添负担。
12. **改了哪些地方**：`tree_get_changed_ranges` 把改过的旧树与重新解析出来的新树并排走一遍，
    找出结构不一致的字节区间——没动过的部分不会被报出来。走的是可见节点，
    隐藏节点的孩子内联展开后再比较。
13. **深树不爆栈**：JSON 的 `repeat` 会编译成一条左倾的隐藏 aux 链，链长等于元素个数，
    两万层的数组就是两万个链接。运行时里所有会顺着树往下走的遍历（S 表达式写出、
    父/兄弟节点查找、`tree_edit`、查询游标）都改成了**显式栈**的迭代版，
    树再深也不会用光机器的栈。词法器也把行列位置做成了增量缓存，不会每扫一个
    token 就从文本开头重算一遍。

## 与上游 tree-sitter 的差异（已文档化的限制）

实现了：词法分析、LR 解析、语法树、节点 API、游标、extra token（注释）、字段名、
别名、S 表达式、错误恢复、错误标记（`has_error`）、后代计数、按字节区间定位节点、
**缺失 token（MISSING 节点）**、**外部扫描器**、**输入回调（UTF-8）**、
**查询引擎**、**增量解析**、**多分支冲突求解**、**多个 grammar 并存**。

没有实现（有意省略）：

- **UTF-16 与自定义解码**：`TSInput` 只支持 UTF-8，其它编码会被拒绝；
- **WASM 绑定**：这是运行时的部署形态而不是运行时功能，需要 wasm 工具链与 JS 胶水层；
- **完整的谓词集合**：查询游标自己算 `#eq?` / `#not-eq?` / `#any-of?` / `#not-any-of?`
  与 `#match?`，别的谓词只解析不求值，交给调用方；
- **并行的版本栈**：上游同时推进多个解析版本，这里是依次回溯各分支再择优，
  结果一致但分支多时更慢；
- **子树级的增量复用**：增量解析复用的是 token 级，不是整棵子树级；
- **外部扫描器状态的精确回退**：扫描器的状态随 token 存在树里，回退到某个栈帧时取的是
  最近的外部 token 的状态，与上游的逐帧快照有细微差别；
 `|` `()`、`\d \w \s` 等简写、
  `(?i)` 与懒惰量词；不支持反向引用、环视（lookaround）、`\b` 之类的零宽断言。
  回溯有 100 万步的上限，病态模式会当成「没匹配」，不会卡死。表达式写错时
  `query_new` 报 `QUERY_ERROR_REGEX`；
- **Query 引擎的边角**：量词不能跟在兄弟组后面；锚点的语义
  覆盖了「父节点的首个子节点 / 紧邻的兄弟 / 最后一个具名子节点」三种情形；
- **错误树与上游不完全一致**：嵌套未闭合的结构（`{"a": [1, 2`）上游会因为错误代价
  选 ERROR 版本，本运行时保留完整结构，插入两个 MISSING 节点。

## 性能

项目自带一个基准程序，它造一棵大树（默认 20000 个对象的 JSON 文档，约 2 MB、
194 万个节点），量解析与查询的耗时：

```bash
nu scripts/c3treesitter.nu -- bench
```

Windows x64 / MSVC / `opt = O2` 下的一次实测：

| 项目 | 结果 |
|---|---|
| 解析 | 460 ms / 轮（约 4.3 MB/s） |
| 查询 `(pair key: (string) @key value: (array) @tags)` | 40000 个匹配，290 ms |
| 树规模 | 1940003 个节点，1380002 个可见后代 |

两个对性能影响最大的改动：

- **词法器的行列位置改成增量缓存**：原来每扫一个 token 都要从文本开头重算一遍行列，
  文本越长越慢（O(n²)），现在只往前走。
- **树的遍历全部改成显式栈**：不是为了速度，是为了不再爆栈；顺带也让查询游标可以
  复用一块遍历缓冲区，少掉每节点一次的分配。

编译级别默认是 `opt = O2`（`project.json`），比 `O0` 快一倍以上；`safe` 仍然开着，
越界与契约检查不会被优化掉。

## 文档

```bash
nu scripts/c3treesitter.nu -- doc
```

会在项目根目录生成 `docs.html`，内容是 c3c docgen 生成的 API 文档。

## 测试

`test/` 覆盖：对象 / 数组 / 标量 / 字符串转义、嵌套结构、空容器、注释（extra）、
非法字符、缺失括号、与上游同形的整棵树结构、子节点与字段名、兄弟节点、字节与行列范围、
Unicode 位置、游标遍历、grammar 表常量、MISSING 节点、查询引擎（30 项）、外部扫描器、
输入回调、增量解析、冲突求解、**改动区间**、**按位置找节点**、**解析器上限**、
**正则引擎**，以及**深树与宽树**（`test_deep.c3`：两万层的嵌套数组、
两万项的宽数组，覆盖解析、S 表达式写出、查询、树编辑与兄弟节点查找——这些路径以前
会顺着树递归两万层，直接把机器的栈用光）。一共 99 项。测试进程会做内存泄漏检查，
因此每个用例都显式 `defer` 掉语法树、解析器、游标、查询与 S 表达式。

`test/fixtures/` 里有两个测试用 grammar：`tree-sitter-ext` 带外部扫描器（读 `@@...@@`
原始块），`tree-sitter-amb` 声明了一个 shift/reduce 冲突。它们只在测试 target 里编译，
不进静态库。生成它们的 C 文件被改名为 `ext_parser.c` / `ext_scanner.c` / `amb_parser.c`，
免得跟 JSON grammar 的 `parser.c` 在构建目录里撞名。

```bash
nu scripts/c3treesitter.nu -- test
```
