# Shared helpers for the c3treesitter nushell scripts.

# Locate the c3c compiler: the C3C environment variable wins, then PATH, then
# the default installation inside the user profile.
export def resolve-c3c [] {
    let configured = ($env.C3C? | default "")
    if $configured != "" {
        return $configured
    }
    let found = (try { which c3c | get path | first } catch {|e| null })
    if $found != null {
        return $found
    }
    let fallback = ($env.USERPROFILE | path join ".c3" | path join "c3c.exe")
    if ($fallback | path exists) {
        return $fallback
    }
    error make {msg: "c3c was not found, point the C3C environment variable at the compiler"}
}

# Run c3c with the given arguments inside the project directory and fail when
# the compiler reports an error.
export def run-c3c [root: string, args: list<string>] {
    let exe = (resolve-c3c)
    let full = (["--path" $root] | append $args)
    let result = (^$exe ...$full | complete)
    if $result.stdout != "" {
        print $result.stdout
    }
    if $result.stderr != "" {
        print -e $result.stderr
    }
    if $result.exit_code != 0 {
        let command = ($full | str join " ")
        error make {msg: $"c3c ($command) failed with exit code ($result.exit_code)"}
    }
}

# All C3 sources of the project, sorted by path.
export def source-files [root: string] {
    let base = ($root | str replace --all "\\" "/")
    let files = (
        [ $"($base)/src" $"($base)/test" $"($base)/examples" ]
        | each {|dir| if ($dir | path exists) { glob $"($dir)/**/*.c3" } else { [] } }
        | flatten
        | where {|file| not ($file | path split | any {|part| $part == "build" }) }
        | sort
    )
    $files
}

# Report the style problems of a single file: trailing whitespace, space
# indentation and a missing final newline.
export def style-issues [path: string] {
    let content = (open --raw $path)
    let source_lines = ($content | lines)
    let ends_with_newline = ($content | str ends-with (char newline))
    let has_carriage_return = ($content | str contains (char carriage_return))
    let trailing = ($source_lines | enumerate | where {|row| ($row.item | str trim --right | str length) != ($row.item | str length) })
    let spaced = ($source_lines | enumerate | where {|row| $row.item | str starts-with "  " })
    let issues = (
        []
        | append (if $ends_with_newline { [] } else { ["missing final newline"] })
        | append (if $has_carriage_return { ["uses CRLF line endings"] } else { [] })
        | append ($trailing | each {|row| $"line ($row.index + 1): trailing whitespace" })
        | append ($spaced | each {|row| $"line ($row.index + 1): space indentation" })
    )
    $issues
}

# Normalise one line: drop the trailing whitespace and turn groups of four
# leading spaces into tabs, which is the C3 style.
export def fix-line [line: string] {
    let trimmed = ($line | str trim --right)
    mut parts = ([])
    mut rest = $trimmed
    while ($rest | str starts-with "    ") {
        $parts = ($parts | append (char tab))
        $rest = ($rest | str substring 4..)
    }
    ($parts | append $rest | str join "")
}
