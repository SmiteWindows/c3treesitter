<*
 Module test_c3_grammar:

 The tests of the c3 grammar, the grammar of the c3 language itself. It
 is the grammar of github.com/c3lang/tree-sitter-c3 and it uses an
 external scanner for the comments and for the real literals.
*>
module test_c3_grammar;
import std::collections::list;
import std::core::mem;
import std::core::string;
import std::core::test;
import std::io;
import std::io::file;
import ts;
import ts_query;
import ts_query_cursor;

<*
 The number of matches that a query finds in a piece of c3 code.
*>
fn uint matches_in(char[] source, char[] query_source)
{
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts_query::Query query = ts_query::query_new(ts::c3_language(), (String)query_source, &error_offset, &error_type))
		{
			defer query.release();
			ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
			defer cursor.release();
			cursor.exec(&query, ts::tree_root_node(&tree));
			ts_query_cursor::QueryMatch match;
			uint count = 0;
			while (cursor.next_match(&match)) count++;
			return count;
		}
		test::@check(false, "the query holds");
		return 0;
	}
	test::@check(false, "the code is parsed");
	return 0;
}

<*
 True when a piece of c3 code is parsed without an error.
*>
fn bool parses_clean(char[] source)
{
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		return !ts::tree_has_error(&tree);
	}
	return false;
}

<*
 The text that the first capture of the first match of a query holds.
*>
fn String first_capture_text(char[] source, char[] query_source)
{
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts_query::Query query = ts_query::query_new(ts::c3_language(), (String)query_source, &error_offset, &error_type))
		{
			defer query.release();
			ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
			defer cursor.release();
			cursor.exec(&query, ts::tree_root_node(&tree));
			ts_query_cursor::QueryMatch match;
			if (cursor.next_match(&match) && match.capture_count > 0)
			{
				uint start = ts::node_start_byte(match.captures[0].node);
				uint end = ts::node_end_byte(match.captures[0].node);
				return (String)source[start..end - 1];
			}
			return (String)"";
		}
	}
	return (String)"";
}

<*
 A whole piece of c3 code is parsed, the root of the tree is the source
 file and the functions are found.
*>
fn void test_c3_grammar_parses_a_module() @test
{
	const char[] SOURCE = "module hello;\n\nimport std::io;\n\nfn int main()\n{\n\tint x = 1;\n\tio::printfn(\"hi %d\", x);\n\treturn 0;\n}\n";
	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse(SOURCE))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		if (try String type = ts::node_type(root))
		{
			test::@check(type.compare_to((String)"source_file") == 0, "the root is the source file");
		}
		else
		{
			test::@check(false, "the root has a type");
		}
		test::@check(!ts::tree_has_error(&tree), "the code has no error");
	}
	else
	{
		test::@check(false, "the code is parsed");
	}
	test::eq(1, (int)matches_in(SOURCE, "(module_declaration)"));
	test::eq(1, (int)matches_in(SOURCE, "(import_declaration)"));
	test::eq(1, (int)matches_in(SOURCE, "(func_definition)"));
}

<*
 A block comment is read by the external scanner of the grammar.
*>
fn void test_c3_grammar_reads_a_block_comment() @test
{
	const char[] SOURCE = "/* a block comment */\n\nfn void f() {}\n";
	test::@check(parses_clean(SOURCE), "the code has no error");
	test::eq(1, (int)matches_in(SOURCE, "(block_comment)"));
	test::eq(1, (int)matches_in(SOURCE, "(func_definition)"));
}

<*
 A doc comment is read by the external scanner of the grammar.
*>
fn void test_c3_grammar_reads_a_doc_comment() @test
{
	const char[] SOURCE = "<* a doc comment *>\n\nfn void f() {}\n";
	test::@check(parses_clean(SOURCE), "the code has no error");
	test::eq(1, (int)matches_in(SOURCE, "(doc_comment)"));
	test::eq(1, (int)matches_in(SOURCE, "(doc_comment_text)"));
}

<*
 A struct is found and it carries the name of the struct.
*>
fn void test_c3_grammar_reads_a_struct() @test
{
	const char[] SOURCE = "struct Point\n{\n\tint x;\n\tint y;\n}\n";
	test::@check(parses_clean(SOURCE), "the code has no error");
	test::eq(1, (int)matches_in(SOURCE, "(struct_declaration name: (type_ident) @name)"));
	String name = first_capture_text(SOURCE, "(struct_declaration name: (type_ident) @name)");
	test::@check(name.compare_to((String)"Point") == 0, "the struct is named Point");
}

<*
 A real literal is read by the external scanner of the grammar. The
 scanner does not mark the end of the token itself, the token ends where
 the scanner stopped.
*>
fn void test_c3_grammar_reads_a_real_literal() @test
{
	const char[] SOURCE = "fn double main()\n{\n\treturn 1000.5;\n}\n";
	test::@check(parses_clean(SOURCE), "the code has no error");
	test::eq(1, (int)matches_in(SOURCE, "(real_literal)"));
	String literal = first_capture_text(SOURCE, "(real_literal) @number");
	test::@check(literal.compare_to((String)"1000.5") == 0, "the literal is 1000.5");
}

<*
 The header of a function carries the name of the function.
*>
fn void test_c3_grammar_reads_a_function_name() @test
{
	const char[] SOURCE = "fn int main()\n{\n\treturn 0;\n}\n";
	test::@check(parses_clean(SOURCE), "the code has no error");
	String name = first_capture_text(SOURCE, "(func_header name: (ident) @fn)");
	test::@check(name.compare_to((String)"main") == 0, "the function is named main");
}

<*
 Code that does not compile is parsed into a tree that holds an error.
*>
fn void test_c3_grammar_finds_an_error() @test
{
	const char[] SOURCE = "fn int main( {}\n";
	test::@check(!parses_clean(SOURCE), "the broken code has an error");
}

<*
 True when the file is there.
*>
fn bool file_exists(String path)
{
	if (try io::File handle = file::open(path, "rb"))
	{
		handle.close();
		return true;
	}
	return false;
}

<*
 The path of the query file of the grammar. The test usually runs in the
 root of the project, the other paths cover the places around it.
*>
fn String find_query_file()
{
	String[4] candidates = {
		"vendor/tree-sitter-c3/queries/highlights.scm",
		"../vendor/tree-sitter-c3/queries/highlights.scm",
		"../../vendor/tree-sitter-c3/queries/highlights.scm",
		"../../../vendor/tree-sitter-c3/queries/highlights.scm"
	};
	foreach (String candidate : candidates)
	{
		if (file_exists(candidate)) return candidate;
	}
	return "";
}

<*
 Read a file into a list of bytes, the list keeps the text.
*>
fn bool read_file(String path, List{char}* buffer)
{
	if (try io::File handle = file::open(path, "rb"))
	{
		defer handle.close();
		char[4096] chunk;
		while (true)
		{
			if (try sz read = handle.read(chunk[0..4095]))
			{
				if (!read) break;
				for (sz i = 0; i < read; i++) buffer.push(chunk[i]);
			}
			else
			{
				break;
			}
		}
		return true;
	}
	return false;
}

<*
 The query of the grammar of c3 is a query that the editors use, it is
 written for tree-sitter itself and it holds every kind of pattern that
 the query language has. The runtime has to be able to read it and to
 find the nodes that it names.
*>
fn void test_c3_grammar_reads_the_query_of_the_grammar() @test
{
	String path = find_query_file();
	if (!path.len) return;

	List{char} text;
	text.init(mem, 64);
	defer text.free();
	test::@check(read_file(path, &text), "the query of the grammar is there");

	uint error_offset = 0;
	uint error_type = 0;
	if (try ts_query::Query query = ts_query::query_new(ts::c3_language(), (String)text.array_view(), &error_offset, &error_type))
	{
		defer query.release();
		test::@check(query.pattern_count() > 40, "the query holds many patterns");

		const char[] SOURCE = "module hello;\n\nstruct Point\n{\n\tint x;\n}\n\nfn int main()\n{\n\tPoint point;\n\tint count = 42;\n\treturn count;\n}\n";
		ts::Parser parser;
		parser.init(ts::c3_language());
		defer parser.release();
		if (try ts::Tree tree = parser.parse(SOURCE))
		{
			defer tree.release();
			ts_query_cursor::QueryCursor cursor = ts_query_cursor::query_cursor_new();
			defer cursor.release();
			cursor.exec(&query, ts::tree_root_node(&tree));
			ts_query_cursor::QueryMatch match;
			uint matches = 0;
			bool has_keyword = false;
			bool has_function = false;
			bool has_type = false;
			while (cursor.next_match(&match))
			{
				matches++;
				for (sz i = 0; i < match.capture_count; i++)
				{
					if (try String name = query.capture_name_for_id(match.captures[i].index))
					{
						if (name.compare_to((String)"keyword.function") == 0) has_keyword = true;
						if (name.compare_to((String)"function") == 0) has_function = true;
						if (name.compare_to((String)"type") == 0) has_type = true;
					}
				}
			}
			test::@check(matches > 10, "the query finds the nodes of the code");
			test::@check(has_keyword, "the query names the keyword of the function");
			test::@check(has_function, "the query names the function");
			test::@check(has_type, "the query names the type");
		}
		else
		{
			test::@check(false, "the code is parsed");
		}
	}
	else
	{
		test::@check(false, "the query of the grammar is read");
	}
}
