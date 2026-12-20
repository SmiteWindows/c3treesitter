<*
 Module test_ext:

 The tests of the external scanner. The grammar of the fixture has an
 external token that the generated lexer cannot read, the scanner of the
 grammar reads it.
*>
module test_ext;
import std::core::string;
import std::core::test;
import ts;
import ts_abi;

<*
 The grammar of the fixture, it has an external scanner.
*>
fn ts::Language ext_language() => ts::language_from_raw(ts_abi::tree_sitter_ext());

fn void test_external_scanner_reads_the_raw_text() @test
{
	ts::Parser parser;
	parser.init(ext_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("hello @@raw text@@ world"))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		test::@check(sexp.str_view().contains("raw_text"), "the external token shows up in the tree");
		test::@check(sexp.str_view().contains("identifier"), "the identifier shows up in the tree");
		test::@check(!sexp.str_view().contains("ERROR"), "the text is parsed without an error");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_external_scanner_token_has_the_right_range() @test
{
	ts::Parser parser;
	parser.init(ext_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("ab @@cd@@ ef"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		sz count = ts::node_child_count(root);
		bool found = false;
		for (sz i = 0; i < count; i++)
		{
			if (try ts::Node child = ts::node_child(root, i))
			{
				if (!is_text(ts::node_type(child) ?? "", "raw_text")) continue;
				found = true;
				test::eq(3, (int)child.start_byte());
				test::eq(9, (int)child.end_byte());
			}
		}
		test::@check(found, "the raw text is a child of the root");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_external_scanner_reports_an_unfinished_block() @test
{
	ts::Parser parser;
	parser.init(ext_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("hello @@raw text"))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		// The block is never closed, the scanner does not return a token
		// and the generated lexer reports the text as an error.
		test::@check(sexp.str_view().contains("ERROR"), "the unfinished block shows up as an error");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

<*
 Compare a name that a grammar owns with a piece of text.
*>
fn bool is_text(String value, String expected)
{
	return value.compare_to(expected) == 0;
}
