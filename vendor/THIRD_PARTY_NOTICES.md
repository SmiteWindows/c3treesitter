# 第三方组件声明

本目录下的文件是第三方项目的产物，它们按各自的许可协议发布，与本仓库自己的代码
（见仓库根目录的 `LICENSE`）分开授权。

## tree-sitter-c3

- 上游：https://github.com/c3lang/tree-sitter-c3
- 取用提交：`c2545c2817e5c43a2caf1a7c455ce86737eb3959`（2026-12-19）
- 许可：MIT License，Copyright (c) 2024 Christian Buttner
- 本目录中的文件：
  - `src/c3_parser.c`：上游 `src/parser.c`，仅改了文件名，避免和 JSON grammar 的
    `parser.c` 在构建目录里撞对象文件名，内容未改。
  - `src/c3_scanner.c`：上游 `src/scanner.c`，同样只改了文件名。
  - `src/tree_sitter/`：上游自带的运行时头文件。
  - `queries/`：上游自带的查询文件（`highlights.scm` / `folds.scm` / `injections.scm`）。

```
MIT License

Copyright (c) 2024 Christian Buttner

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## tree-sitter-json

- 上游：https://github.com/tree-sitter/tree-sitter-json
- 上游版本：0.24.8（取用提交 `254c42a6476413b776221e03982ac8ae159eeb72`，2026-08-17）
- 许可：The MIT License (MIT)，Copyright (c) 2014 Max Brunsfeld
- 本目录中的文件：`src/parser.c` 由上游语法用 tree-sitter CLI 以 `--abi 15`
  重新生成（上游仓库自身还是 ABI 14），内容是生成产物，与上游同源同许可。

```
MIT License

Copyright (c) 2014 Max Brunsfeld

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## tree-sitter 运行时头文件

- 上游：https://github.com/tree-sitter/tree-sitter
- 许可：The MIT License (MIT)，Copyright (c) 2018 Max Brunsfeld
- 本目录中的文件：`tree_sitter/parser.h`、`tree_sitter/alloc.h`、`tree_sitter/array.h`，
  即 tree-sitter 运行时公开的头文件，供生成的 `parser.c` 编译使用。

```
MIT License

Copyright (c) 2018 Max Brunsfeld

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
