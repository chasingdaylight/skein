//! The TextMate grammar of TaskJuggler's language for editors (#480), its
//! keywords those of Skein's own tables (grammar/Context.zig), so that the
//! two agree. `zig build textmate` writes it to the VS Code extension
//! (`editors/vscode/syntaxes/taskjuggler.tmLanguage.json`), and a test
//! checks that the file there is what it writes.

const std = @import("std");

const Context = @import("grammar/Context.zig");

const Error = std.mem.Allocator.Error;

/// The path of the grammar in the repository
pub const path = "editors/vscode/syntaxes/taskjuggler.tmLanguage.json";

/// Every keyword of the language, each once, sorted
pub fn keywords(arena: std.mem.Allocator) Error![]const []const u8 {
    var set: std.array_hash_map.String(void) = .empty;
    inline for (@typeInfo(Context.Name).@"enum".field_names) |name| {
        for (Context.attrs(@field(Context.Name, name))) |at| try set.put(arena, at.keyword.word, {});
    }
    const out = try arena.dupe([]const u8, set.keys());
    std.mem.sort([]const u8, out, {}, lessThan);
    return out;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

/// The grammar, as JSON
pub fn grammar(arena: std.mem.Allocator) Error![]const u8 {
    const words = try std.mem.join(arena, "|", try keywords(arena));
    return arena.print(
        \\{{
        \\  "$schema": "https://raw.githubusercontent.com/martinring/tmlanguage/master/tmlanguage.json",
        \\  "name": "TaskJuggler",
        \\  "scopeName": "source.tjp",
        \\  "comment": "Written by 'zig build textmate' from Skein's keyword tables (src/taskjuggler/textmate.zig); regenerated, not edited.",
        \\  "patterns": [
        \\    {{ "include": "#comment" }},
        \\    {{ "include": "#string" }},
        \\    {{ "include": "#macro-call" }},
        \\    {{ "include": "#declaration" }},
        \\    {{ "include": "#date" }},
        \\    {{ "include": "#amount" }},
        \\    {{ "include": "#number" }},
        \\    {{ "include": "#keyword" }},
        \\    {{ "include": "#relative-id" }}
        \\  ],
        \\  "repository": {{
        \\    "comment": {{
        \\      "patterns": [
        \\        {{ "name": "comment.line.number-sign.tjp", "match": "#.*$" }},
        \\        {{ "name": "comment.line.double-slash.tjp", "match": "//.*$" }},
        \\        {{ "name": "comment.block.tjp", "begin": "/\\*", "end": "\\*/" }}
        \\      ]
        \\    }},
        \\    "string": {{
        \\      "patterns": [
        \\        {{ "name": "string.quoted.double.tjp", "begin": "\"", "end": "\"", "patterns": [{{ "name": "constant.character.escape.tjp", "match": "\\\\." }}, {{ "include": "#macro-call" }}] }},
        \\        {{ "name": "string.quoted.single.tjp", "begin": "'", "end": "'", "patterns": [{{ "name": "constant.character.escape.tjp", "match": "\\\\." }}, {{ "include": "#macro-call" }}] }},
        \\        {{ "name": "string.unquoted.cut.tjp", "begin": "-8<-", "end": "->8-" }}
        \\      ]
        \\    }},
        \\    "macro-call": {{
        \\      "name": "variable.other.macro.tjp",
        \\      "begin": "[$?]\\{{",
        \\      "end": "\\}}",
        \\      "patterns": [{{ "include": "#string" }}, {{ "include": "#macro-call" }}]
        \\    }},
        \\    "declaration": {{
        \\      "match": "\\b(task|resource|account|shift|macro|supplement\\s+(?:task|resource|account|shift))\\s+([A-Za-z_][A-Za-z0-9_.]*)",
        \\      "captures": {{ "1": {{ "name": "storage.type.tjp" }}, "2": {{ "name": "entity.name.tjp" }} }}
        \\    }},
        \\    "date": {{
        \\      "name": "constant.numeric.date.tjp",
        \\      "match": "\\b\\d{{4}}-\\d{{1,2}}-\\d{{1,2}}(?:-\\d{{1,2}}:\\d{{2}}(?::\\d{{2}})?)?(?:-[+-]\\d{{4}})?"
        \\    }},
        \\    "amount": {{
        \\      "name": "constant.numeric.amount.tjp",
        \\      "match": "(?<![\\w.])[+-]?\\d+(?:\\.\\d+)?(?:min|h|d|w|m|y)\\b"
        \\    }},
        \\    "number": {{
        \\      "name": "constant.numeric.tjp",
        \\      "match": "(?<![\\w.])[+-]?\\d+(?:\\.\\d+)?\\b"
        \\    }},
        \\    "keyword": {{
        \\      "name": "keyword.other.tjp",
        \\      "match": "(?<![\\w.!])(?:[A-Za-z_][A-Za-z0-9_]*:)?(?:{s})(?![\\w.])"
        \\    }},
        \\    "relative-id": {{
        \\      "name": "variable.other.reference.tjp",
        \\      "match": "!+[A-Za-z_][A-Za-z0-9_.]*"
        \\    }}
        \\  }}
        \\}}
        \\
    , .{words});
}
