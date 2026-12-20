<*
 Module highlight_c3:

 A tool that highlights c3 code with a query of the grammar of c3. It
 reads the query file, runs it over a c3 file and prints the text with
 ansi colors. With --html it writes the same text as a html page that
 uses the same colors, the page goes to the screen or to the file that
 the -o option names.

 Usage:
	highlight_c3 [--html] [-o out.html] <file.c3> [query.scm]
*>
module highlight_c3;

import std::collections::list;
import std::core::mem;
import std::core::string;
import std::io;
import std::io::file;
import file_text;
import highlight_render;
import ts;

<*
 The query that is used when the caller does not name one.
*>
const char[] DEFAULT_QUERY = "vendor/tree-sitter-c3/queries/highlights.scm";

<*
 The text of the usage of the tool.
*>
const char[] USAGE = "usage: highlight_c3 [--html] [-o out.html] <file.c3> [query.scm]";

<*
 Write the page to the file that the caller named or to the screen. The
 summary of the run goes to the screen, when the page goes to the screen
 as well the summary goes to the error stream so that the page stays a
 valid html document.
*>
fn void write_page(DString* page, String out_path, String code_path, usz matches, usz bytes)
{
	String text = (String)page.str_view();
	if (!out_path.len)
	{
		io::printn(text);
		io::eprintfn("%s: %d matches, %d bytes", code_path, (int)matches, (int)bytes);
		return;
	}
	if (try io::File handle = file::open(out_path, "wb"))
	{
		defer handle.close();
		if (try sz written = io::fprint(&handle, text))
		{
			io::printfn("%s: %d bytes written", out_path, (int)written);
			return;
		}
	}
	io::printfn("%s: the file cannot be written", out_path);
}

<*
 Highlight one file with one query and print the text.
*>
fn void highlight(String code_path, String query_path, String out_path, bool html)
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
				color_of.push(highlight_render::COLOR_NONE);
				span_size.push(0);
			}

			usz matches = highlight_render::paint(source, &query, &tree, &color_of, &span_size);

			DString out;
			out.init(mem, source.len * 2 + 4096);
			defer out.free();
			if (html)
			{
				highlight_render::append_html(&out, code_path, source, &color_of, matches);
				write_page(&out, out_path, code_path, matches, (usz)source.len);
				return;
			}
			highlight_render::append_ansi(&out, source, &color_of);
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
	String code_path = "";
	String query_path = DEFAULT_QUERY;
	String out_path = "";
	bool html = false;
	usz positional = 0;
	for (usz i = 1; i < args.len; i++)
	{
		String arg = args[i];
		if (arg.compare_to((String)"--html") == 0)
		{
			html = true;
			continue;
		}
		if (arg.compare_to((String)"-o") == 0)
		{
			if (i + 1 >= args.len)
			{
				io::printn((String)USAGE);
				return;
			}
			i++;
			out_path = args[i];
			continue;
		}
		if (positional == 0)
		{
			code_path = arg;
		}
		else if (positional == 1)
		{
			query_path = arg;
		}
		else
		{
			io::printn((String)USAGE);
			return;
		}
		positional++;
	}
	if (!code_path.len)
	{
		io::printn((String)USAGE);
		return;
	}
	highlight(code_path, query_path, out_path, html);
}
