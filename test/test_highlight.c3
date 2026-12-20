<*
 Module test_highlight:

 The tests of the rendering of a highlighted file. The module of the
 examples paints the text with the colors of the captures of a query and
 it writes the text either with ansi colors or as a html page.
*>
module test_highlight;

import std::collections::list;
import std::core::mem;
import std::core::string;
import std::core::test;
import highlight_render;
import ts;

<*
 A small piece of c3 code.
*>
const char[] SOURCE = "module hello;\n\nfn int main()\n{\n\tint count = 42;\n\treturn count;\n}\n";

<*
 Build the html page of a piece of code with one query.
*>
fn void build_html(DString* out, char[] source, char[] query_source)
{
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts::Query query = ts::query_new(ts::c3_language(), (String)query_source, &error_offset, &error_type))
		{
			defer ts::query_release(&query);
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
			highlight_render::append_html(out, "hello.c3", source, &color_of, matches);
			return;
		}
	}
	test::@check(false, "the page is built");
}

<*
 The text of a file is escaped before it goes into a html page.
*>
fn void test_highlight_escapes_the_text() @test
{
	DString out;
	out.init(mem, 128);
	defer out.free();
	highlight_render::append_escaped(&out, "a < b & c > d");
	String text = (String)out.str_view();
	test::@check(text.contains((String)"a &lt; b &amp; c &gt; d"), "the text is escaped");
}

<*
 The name of a capture decides the color of the text, the way that the
 editors do it.
*>
fn void test_highlight_maps_the_capture_names_to_colors() @test
{
	test::eq((int)highlight_render::kind_of("keyword.function"), (int)highlight_render::COLOR_KEYWORD_FUNCTION);
	test::eq((int)highlight_render::kind_of("keyword"), (int)highlight_render::COLOR_KEYWORD);
	test::eq((int)highlight_render::kind_of("function"), (int)highlight_render::COLOR_FUNCTION);
	test::eq((int)highlight_render::kind_of("type"), (int)highlight_render::COLOR_TYPE);
	test::eq((int)highlight_render::kind_of("comment"), (int)highlight_render::COLOR_COMMENT);
	test::eq((int)highlight_render::kind_of("number"), (int)highlight_render::COLOR_NUMBER);
	test::eq((int)highlight_render::kind_of("spell"), (int)highlight_render::COLOR_NONE);
	test::eq((int)highlight_render::kind_of("nothing"), (int)highlight_render::COLOR_NONE);
}

<*
 Every color has a css class and an ansi code.
*>
fn void test_highlight_maps_the_colors_to_css_classes() @test
{
	test::@check(highlight_render::css_class(highlight_render::COLOR_KEYWORD).compare_to((String)"kw") == 0, "the keyword class is kw");
	test::@check(highlight_render::css_class(highlight_render::COLOR_KEYWORD_FUNCTION).compare_to((String)"kwfn") == 0, "the function keyword class is kwfn");
	test::@check(highlight_render::css_class(highlight_render::COLOR_FUNCTION).compare_to((String)"fn") == 0, "the function class is fn");
	test::@check(highlight_render::css_class(highlight_render::COLOR_COMMENT).compare_to((String)"com") == 0, "the comment class is com");
	test::@check(highlight_render::css_class(highlight_render::COLOR_NONE).compare_to((String)"") == 0, "the plain text has no class");
	test::@check(highlight_render::ansi_code(highlight_render::COLOR_KEYWORD).compare_to((String)"[35m") == 0, "the keyword is magenta");
	test::@check(highlight_render::ansi_code(highlight_render::COLOR_NONE).compare_to((String)"[0m") == 0, "the plain text has no color");
}

<*
 The html page holds the code of the file, the colored parts of the code
 are spans with a class.
*>
fn void test_highlight_writes_a_html_page() @test
{
	DString out;
	out.init(mem, 4096);
	defer out.free();
	build_html(&out, SOURCE, "(integer_literal) @number");
	String page = (String)out.str_view();
	test::@check(page.contains((String)"<!DOCTYPE html>"), "the page is a html document");
	test::@check(page.contains((String)"<div class=\"code\">"), "the page holds the code");
	test::@check(page.contains((String)"<span class=\"ln\">1</span>"), "the page numbers the lines");
	test::@check(page.contains((String)"<span class=\"num\">42</span>"), "the number is a span of its own");
	test::@check(page.contains((String)"hello.c3"), "the page names the file");
}

<*
 The ansi output holds the text of the file and the escape codes of the
 colors.
*>
fn void test_highlight_writes_the_ansi_colors() @test
{
	DString out;
	out.init(mem, 256);
	defer out.free();
	List{ushort} color_of;
	color_of.init(mem, 2);
	defer color_of.free();
	color_of.push(highlight_render::COLOR_KEYWORD);
	color_of.push(highlight_render::COLOR_KEYWORD);
	char[] source = "ab";
	highlight_render::append_ansi(&out, source, &color_of);
	String text = (String)out.str_view();
	test::@check(text.contains((String)"ab"), "the text is there");
	test::@check(text.contains((String)"[35m"), "the color of the keyword is there");
	test::@check(text.ends_with((String)"[0m"), "the color is closed");
}
