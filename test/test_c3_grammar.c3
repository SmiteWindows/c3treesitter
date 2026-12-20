<*
 Module test_c3_grammar:

 The tests of the c3 grammar, the grammar of the c3 language itself. It
 is the grammar of github.com/c3lang/tree-sitter-c3 and it uses an
 external scanner for the comments and for the real literals.
*>
module test_c3_grammar;
import std::core::string;
import std::core::test;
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
