<*
 Module highlight_render:

 The rendering of a highlighted c3 file. The colors come from the names of
 the captures of a query, the queries of the grammars name their captures
 the way that the editors do. The module paints every byte of the text
 with a color and it writes the text either with ansi colors or as a html
 page that uses the same colors.
*>
module highlight_render;

import std::collections::list;
import std::core::string;
import ts;

<*
 The colors that the module uses, a capture without a color keeps the
 color of the plain text.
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
 The name of the css class of a color, the plain text has no class.
*>
fn String css_class(ushort kind)
{
	switch (kind)
	{
		case COLOR_KEYWORD: return "kw";
		case COLOR_KEYWORD_FUNCTION: return "kwfn";
		case COLOR_FUNCTION: return "fn";
		case COLOR_TYPE: return "type";
		case COLOR_VARIABLE: return "var";
		case COLOR_STRING: return "str";
		case COLOR_NUMBER: return "num";
		case COLOR_COMMENT: return "com";
		case COLOR_CONSTANT: return "const";
		case COLOR_OPERATOR: return "op";
		case COLOR_PUNCTUATION: return "punc";
		case COLOR_MODULE: return "mod";
		case COLOR_ATTRIBUTE: return "attr";
		case COLOR_LABEL: return "label";
		case COLOR_CHARACTER: return "chr";
		default: return "";
	}
}

<*
 Append the text to the output, the characters that end a tag or that
 start an entity are replaced by their entity.
*>
fn void append_escaped(DString* out, String text)
{
	for (sz i = 0; i < text.len; i++)
	{
		char c = text[i];
		if (c == '&')
		{
			out.append_string("&amp;");
		}
		else if (c == '<')
		{
			out.append_string("&lt;");
		}
		else if (c == '>')
		{
			out.append_string("&gt;");
		}
		else if (c == '"')
		{
			out.append_string("&quot;");
		}
		else
		{
			out.append_char(c);
		}
	}
}

<*
 Append the style of the html page to the output.
*>
fn void append_style(DString* out)
{
	out.append_string("body { background: #1e1e2e; color: #cdd6f4; margin: 0; padding: 24px; }\n");
	out.append_string("body { font-family: \"Segoe UI\", system-ui, sans-serif; }\n");
	out.append_string("header { border-bottom: 1px solid #313244; color: #89b4fa; padding-bottom: 8px; }\n");
	out.append_string("header { font-family: \"Cascadia Code\", Consolas, monospace; font-size: 14px; }\n");
	out.append_string(".code { font-family: \"Cascadia Code\", Consolas, monospace; font-size: 14px; }\n");
	out.append_string(".code { line-height: 1.5; overflow-x: auto; padding: 12px 0; }\n");
	out.append_string(".line { white-space: pre; }\n");
	out.append_string(".ln { color: #45475a; display: inline-block; padding-right: 18px; text-align: right; }\n");
	out.append_string(".ln { user-select: none; width: 4ch; }\n");
	out.append_string("footer { border-top: 1px solid #313244; color: #6c7086; font-size: 12px; padding-top: 8px; }\n");
	out.append_string(".kw { color: #f38ba8; }\n");
	out.append_string(".kwfn { color: #89b4fa; }\n");
	out.append_string(".fn { color: #94e2d5; }\n");
	out.append_string(".type { color: #f9e2af; }\n");
	out.append_string(".var { color: #cdd6f4; }\n");
	out.append_string(".str { color: #a6e3a1; }\n");
	out.append_string(".num { color: #74c7ec; }\n");
	out.append_string(".com { color: #6c7086; font-style: italic; }\n");
	out.append_string(".const { color: #f9e2af; }\n");
	out.append_string(".op { color: #bac2de; }\n");
	out.append_string(".punc { color: #9399b2; }\n");
	out.append_string(".mod { color: #cba6f7; }\n");
	out.append_string(".attr { color: #fab387; }\n");
	out.append_string(".label { color: #f5c2e7; }\n");
	out.append_string(".chr { color: #a6e3a1; }\n");
}

<*
 Append the text of the file with ansi colors to the output.
*>
fn void append_ansi(DString* out, char[] source, List{ushort}* color_of)
{
	ushort current = COLOR_NONE;
	for (sz i = 0; i < (sz)source.len; i++)
	{
		ushort kind = color_of.get(i);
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
}

<*
 Append the text of the file as a html page to the output. Every line of
 the file is one row with the number of the line and the text of the line,
 the colored parts of the text are spans with a class.
*>
fn void append_html(DString* out, String path, char[] source, List{ushort}* color_of, usz matches)
{
	out.append_string("<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n");
	out.append_string("<meta charset=\"utf-8\">\n<title>");
	append_escaped(out, path);
	out.append_string("</title>\n<style>\n");
	append_style(out);
	out.append_string("</style>\n</head>\n<body>\n<header>");
	append_escaped(out, path);
	out.append_string("</header>\n<div class=\"code\">");

	sz line_number = 1;
	sz start = 0;
	while (start < (sz)source.len)
	{
		sz end = start;
		while (end < (sz)source.len && source[end] != '\n') end++;

		out.append_string("<div class=\"line\"><span class=\"ln\">");
		out.appendf("%d", (int)line_number);
		out.append_string("</span>");

		sz at = start;
		while (at < end)
		{
			ushort kind = color_of.get(at);
			sz stop = at + 1;
			while (stop < end && color_of.get(stop) == kind) stop++;
			if (kind == COLOR_NONE)
			{
				append_escaped(out, (String)source[at..stop - 1]);
			}
			else
			{
				out.append_string("<span class=\"");
				out.append_string(css_class(kind));
				out.append_string("\">");
				append_escaped(out, (String)source[at..stop - 1]);
				out.append_string("</span>");
			}
			at = stop;
		}

		out.append_string("</div>");
		if (end >= (sz)source.len) break;
		start = end + 1;
		line_number++;
	}

	out.append_string("</div>\n<footer>");
	out.appendf("%d matches, %d bytes", (int)matches, (int)source.len);
	out.append_string("</footer>\n</body>\n</html>\n");
}

<*
 Give every byte of the text the color of the smallest capture that covers
 it and return the number of matches of the query.

 @require query != null : "The query must be given"
 @require tree != null : "The tree must be given"
 @require color_of != null : "The colors must be given"
 @require span_size != null : "The sizes of the spans must be given"
*>
fn usz paint(char[] source, ts::Query* query, ts::Tree* tree, List{ushort}* color_of, List{uint}* span_size)
{
	usz matches = 0;
	ts::QueryCursor cursor = ts::query_cursor_new();
	defer ts::query_cursor_release(&cursor);
	ts::query_cursor_exec(&cursor, query, ts::tree_root_node(tree));
	ts::QueryMatch match;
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
			if (try String name = ts::query_capture_name_for_id(query, match.captures[i].index))
			{
				ushort kind = kind_of(name);
				uint size = end - start;
				for (sz b = (sz)start; b < (sz)end; b++)
				{
					if (!span_size.get(b) || size < span_size.get(b))
					{
						span_size.set(b, size);
						color_of.set(b, kind);
					}
				}
			}
		}
	}
	return matches;
}
