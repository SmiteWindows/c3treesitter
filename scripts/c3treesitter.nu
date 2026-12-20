#!/usr/bin/env nu
# c3treesitter build, test and maintenance helper.
#
# Usage (the -- separator is required so nushell forwards the flags):
#   nu scripts/c3treesitter.nu -- build
#   nu scripts/c3treesitter.nu -- test
#   nu scripts/c3treesitter.nu -- clean
#   nu scripts/c3treesitter.nu -- fmt
#   nu scripts/c3treesitter.nu -- fmt --fix
#   nu scripts/c3treesitter.nu -- package
#   nu scripts/c3treesitter.nu -- doc
#   nu scripts/c3treesitter.nu -- demo
#   nu scripts/c3treesitter.nu -- bench
#   nu scripts/c3treesitter.nu -- all

use lib/c3treesitter.nu *

# The project root, derived from the location of this script at parse time.
const PROJECT_ROOT = (path self | path dirname | path join ".." | path expand)

# Build the static library, the source library and the demo program.
def build [...rest: string] {
    print "==> building the static library"
    run-c3c $PROJECT_ROOT ["build" "c3treesitter"]
    print "==> building the source library"
    run-c3c $PROJECT_ROOT ["build" "c3treesitter_src"]
    print "==> building the demo program"
    run-c3c $PROJECT_ROOT ["build" "c3treesitter_demo"]
}

# Run the unit tests.
def test [...rest: string] {
    print "==> running the unit tests"
    run-c3c $PROJECT_ROOT ["test" "c3treesitter_test"]
}

# Remove the build output.
def clean [...rest: string] {
    let output = ($PROJECT_ROOT | path join "build")
    let consumer = ($PROJECT_ROOT | path join "examples" | path join "consumer" | path join "build")
    mut removed = 0
    if ($output | path exists) {
        rm -rf $output
        print $"removed ($output)"
        $removed += 1
    }
    if ($consumer | path exists) {
        rm -rf $consumer
        print $"removed ($consumer)"
        $removed += 1
    }
    if $removed == 0 {
        print "nothing to clean"
    }
}

# Check the source style, with --fix the indentation, the trailing whitespace
# and the final newline are repaired.
def fmt [...rest: string] {
    let fix = ("--fix" in $rest)
    mut problems = 0
    for file in (source-files $PROJECT_ROOT) {
        let issues = (style-issues $file)
        if ($issues | is-empty) {
            continue
        }
        $problems += ($issues | length)
        print $"($file)"
        for issue in $issues {
            print $"  ($issue)"
        }
        if $fix {
            let content = (open --raw $file)
            let patched = (
                $content
                | lines
                | each {|line| fix-line $line }
                | str join (char newline)
            )
            let final = (if ($patched | is-empty) { "" } else { [$patched (char newline)] | str join "" })
            $final | save --force $file
        }
    }
    if $problems == 0 {
        print "style is clean"
    } else if $fix {
        print $"fixed ($problems) style problems"
    } else {
        error make {msg: $"($problems) style problems found, run with --fix to repair them"}
    }
}

# Package the runtime as a source library and verify it with the consumer
# example, the consumer links against the packaged library only.
def package [...rest: string] {
    print "==> building the source library"
    run-c3c $PROJECT_ROOT ["build" "c3treesitter_src"]
    print "==> verifying the packaged library with the consumer example"
    let consumer_dir = ($PROJECT_ROOT | path join "examples" | path join "consumer")
    run-c3c $consumer_dir ["run" "consumer"]
}

# Generate the API documentation with c3c docgen.
def doc [...rest: string] {
    print "==> generating the documentation"
    run-c3c $PROJECT_ROOT ["docgen"]
}

# Build and run the demo program.
def demo [...rest: string] {
    print "==> running the demo program"
    run-c3c $PROJECT_ROOT ["run" "c3treesitter_demo"]
}

# Build and run the benchmark program.
def bench [...rest: string] {
    print "==> running the benchmark"
    run-c3c $PROJECT_ROOT ["run" "bench"]
}

# Clean, build, test, package and run the demo.
def all [...rest: string] {
    clean
    build
    test
    package
    demo
}

def main [command: string, ...args: string] {
    match $command {
        "build" => { build ...$args }
        "test" => { test ...$args }
        "clean" => { clean ...$args }
        "fmt" => { fmt ...$args }
        "package" => { package ...$args }
        "doc" => { doc ...$args }
        "demo" => { demo ...$args }
        "bench" => { bench ...$args }
        "all" => { all ...$args }
        _ => {
            print $"unknown command: ($command)"
            print "commands: build, test, clean, fmt, package, doc, demo, bench, all"
            exit 1
        }
    }
}
