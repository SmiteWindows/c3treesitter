<*
 Module highlight_c3:

 A tool that highlights c3 code with a query of the grammar of c3. It
 reads the query file, runs it over a c3 file and prints the text with
 ansi colors. The colors come from the name of the capture, the query of
 the grammar names its captures the way that the editors do.

 Usage:
	highlight_c3 <file.c3> [query.scm]
*>
module highlight_c3;

import std::collections::list;
import std::core::mem;
import std::core::string;
import std::io;
import file_text;
import ts;

<*
 The query that is used when the caller does not name one.
*>
const char[] DEFAULT_QUERY = "vendor/tree-sitter-c3/queries/highlights.scm";

<*
 The colors that the tool uses.
*>
const ushort COLOR_NONE = 0;
const ushort COLOR_KEYWORD = 1;
const ushort COLOR_KEYWORD_FUNCTION = 2;
const ushort COLOR_FUNCTION = 3;
const ushort COLOR_TYPE = 4;
const ushort COLOR_VARIABLE = 5;
const ushort COLOR_STRING = 6;
const ushort COLOR_NUMBER = 7;
const ushort COLOR_COMMENT = 8;
const ushort COLOR_CONSTANT = 9;
const ushort COLOR_OPERATOR = 10;
const ushort COLOR_PUNCTUATION = 11;
const ushort COLOR_MODULE = 12;
const ushort COLOR_ATTRIBUTE = 13;
const ushort COLOR_LABEL = 14;
const ushort COLOR_CHARACTER = 15;

<*
 The color that belongs to the name of a capture.
*>
fn ushort kind_of(String name)
{
	if (name.starts_with("spell")) return COLOR_NONE;
	if (name.starts_with("keyword.function")) return COLOR_KEYWORD_FUNCTION;
	if (name.starts_with("keyword")) return COLOR_KEYWORD;
	if (name.starts_with("function")) return COLOR_FUNCTION;
	if (name.starts_with("type")) return COLOR_TYPE;
	if (name.starts_with("variable")) return COLOR_VARIABLE;
	if (name.starts_with("string")) return COLOR_STRING;
	if (name.starts_with("number")) return COLOR_NUMBER;
	if (name.starts_with("comment")) return COLOR_COMMENT;
	if (name.starts_with("constant")) return COLOR_CONSTANT;
	if (name.starts_with("boolean")) return COLOR_CONSTANT;
	if (name.starts_with("operator")) return COLOR_OPERATOR;
	if (name.starts_with("punctuation")) return COLOR_PUNCTUATION;
	if (name.starts_with("module")) return COLOR_MODULE;
	if (name.starts_with("attribute")) return COLOR_ATTRIBUTE;
	if (name.starts_with("label")) return COLOR_LABEL;
	if (name.starts_with("character")) return COLOR_CHARACTER;
	return COLOR_NONE;
}

<*
 The ansi code of a color, the escape character is not part of it.
*>
fn String ansi_code(ushort kind)
{
	switch (kind)
	{
		case COLOR_KEYWORD: return "[35m";
		case COLOR_KEYWORD_FUNCTION: return "[34m";
		case COLOR_FUNCTION: return "[36m";
		case COLOR_TYPE: return "[33m";
		case COLOR_VARIABLE: return "[37m";
		case COLOR_STRING: return "[32m";
		case COLOR_NUMBER: return "[96m";
		case COLOR_COMMENT: return "[90m";
		case COLOR_CONSTANT: return "[33m";
		case COLOR_OPERATOR: return "[37m";
		case COLOR_PUNCTUATION: return "[90m";
		case COLOR_MODULE: return "[35m";
		case COLOR_ATTRIBUTE: return "[33m";
		case COLOR_LABEL: return "[35m";
		case COLOR_CHARACTER: return "[32m";
		default: return "[0m";
	}
}

<*
 Highlight one file with one query and print the text.
*>
fn void highlight(String code_path, String query_path)
{
	List{char} code;
	code.init(mem, 64);
	defer code.free();
	if (!file_text::read_file(code_path, &code))
	{
		io::printfn("%s: the file cannot be read", code_path);
		return;
	}
	List{char} query_text;
	query_text.init(mem, 64);
	defer query_text.free();
	if (!file_text::read_file(query_path, &query_text))
	{
		io::printfn("%s: the query cannot be read", query_path);
		return;
	}

	uint error_offset = 0;
	uint error_type = 0;
	if (try ts::Query query = ts::query_new(ts::c3_language(), (String)query_text.array_view(), &error_offset, &error_type))
	{
		defer ts::query_release(&query);
		ts::Parser parser;
		parser.init(ts::c3_language());
		defer parser.release();
		char[] source = code.array_view();
		if (try ts::Tree tree = parser.parse(source))
		{
			defer tree.release();

			// The color of every byte of the text, the smallest span
			// that covers a byte wins.
			List{ushort} color_of;
			color_of.init(mem, source.len);
			defer color_of.free();
			List{uint} span_size;
			span_size.init(mem, source.len);
			defer span_size.free();
			for (sz i = 0; i < (sz)source.len; i++)
			{
				color_of.push(COLOR_NONE);
				span_size.push(0);
			}

			ts::QueryCursor cursor = ts::query_cursor_new();
			defer ts::query_cursor_release(&cursor);
			ts::query_cursor_exec(&cursor, &query, ts::tree_root_node(&tree));
			ts::QueryMatch match;
			usz matches = 0;
			while (ts::query_cursor_next_match(&cursor, &match))
			{
				matches++;
				for (sz i = 0; i < match.capture_count; i++)
				{
					ts::Node node = match.captures[i].node;
					uint start = ts::node_start_byte(node);
					uint end = ts::node_end_byte(node);
					if (end > source.len) end = (uint)source.len;
					if (start >= end) continue;
					if (try String name = ts::query_capture_name_for_id(&query, match.captures[i].index))
					{
						ushort kind = kind_of(name);
						uint size = end - start;
						for (sz b = (sz)start; b < (sz)end; b++)
						{
							if (!span_size[b] || size < span_size[b])
							{
								span_size[b] = size;
								color_of[b] = kind;
							}
						}
					}
				}
			}

			DString out;
			out.init(mem, source.len + 64);
			defer out.free();
			ushort current = COLOR_NONE;
			for (sz i = 0; i < (sz)source.len; i++)
			{
				ushort kind = color_of[i];
				if (kind != current)
				{
					out.append_char((char)27);
					out.append_string("[0m");
					if (kind != COLOR_NONE)
					{
						out.append_char((char)27);
						out.append_string(ansi_code(kind));
					}
					current = kind;
				}
				out.append_char(source[i]);
			}
			out.append_char((char)27);
			out.append_string("[0m");
			io::printfn("%s", (String)out.str_view());
			io::printfn("");
			io::printfn("%s: %d matches, %d bytes", code_path, (int)matches, (int)source.len);
			return;
		}
		io::printfn("%s: the parse produced no tree", code_path);
		return;
	}
	io::printfn("%s: the query has an error at %d (type %d)", query_path, (int)error_offset, (int)error_type);
}

fn void main(String[] args)
{
	if (args.len < 2)
	{
		io::printn("usage: highlight_c3 <file.c3> [query.scm]");
		return;
	}
	String query_path = DEFAULT_QUERY;
	if (args.len > 2) query_path = args[2];
	highlight(args[1], query_path);
}
