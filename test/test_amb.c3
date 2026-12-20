<*
 Module test_amb:

 The tests of the grammar that has a conflict. The grammar gives more than
 one way to go on, the parser has to choose one of them.
*>
module test_amb;
import std::core::string;
import std::core::test;
import ts;
import ts_abi;

<*
 The grammar of the fixture, it has a conflict.
*>
fn ts::Language amb_language() => ts::language_from_raw(ts_abi::tree_sitter_amb());

fn void test_conflict_prefers_the_pair() @test
{
	ts::Parser parser;
	parser.init(amb_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("a a"))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		// The text can be two items or one pair, the parser takes the
		// one with the fewest nodes.
		test::@check(sexp.str_view().contains("pair"), "the pair shows up in the tree");
		test::@check(!sexp.str_view().contains("ERROR"), "the text is parsed without an error");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_conflict_with_one_word() @test
{
	ts::Parser parser;
	parser.init(amb_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("a"))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		test::@check(sexp.str_view().contains("item"), "the item shows up in the tree");
		test::@check(!sexp.str_view().contains("ERROR"), "the text is parsed without an error");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}
