<*
 Module test_incremental:

 The tests of the incremental parse. A tree that is parsed again after a
 change uses the tokens that the change did not touch.
*>
module test_incremental;
import std::core::string;
import std::core::test;
import ts;

<*
 The change that replaces the text between two places.
*>
fn ts::InputEdit edit_at(uint start_byte, uint old_end_byte, uint new_end_byte)
{
	ts::InputEdit edit;
	edit.start_byte = start_byte;
	edit.old_end_byte = old_end_byte;
	edit.new_end_byte = new_end_byte;
	edit.start_point = (ts::Point){ .row = 0, .column = start_byte };
	edit.old_end_point = (ts::Point){ .row = 0, .column = old_end_byte };
	edit.new_end_point = (ts::Point){ .row = 0, .column = new_end_byte };
	return edit;
}

fn void test_edit_moves_the_end_of_the_tree() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		ts::tree_edit(&tree, edit_at(6, 7, 8), "{\"a\": 12}");
		ts::Node root = ts::tree_root_node(&tree);
		test::eq(9, (int)root.end_byte());
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_parse_again_with_the_old_tree() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		ts::tree_edit(&tree, edit_at(6, 7, 8), "{\"a\": 12}");
		if (try ts::Tree second = ts::parser_parse_with_old_tree(&parser, &tree, "{\"a\": 12}"))
		{
			defer second.release();
			ts::DString sexp = ts::node_sexp(ts::tree_root_node(&second));
			defer sexp.free();
			test::@check(sexp.str_view().contains("number"), "the number shows up in the tree");
			ts::Node root = ts::tree_root_node(&second);
			test::eq(9, (int)root.end_byte());
			test::@check(ts::node_descendant_count(root) > 0, "the tree is built again");
		}
		else
		{
			test::@check(false, "the text is parsed again");
		}
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_parse_again_with_a_changed_value() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1, \"b\": 2}"))
	{
		defer tree.release();
		// The value of the second pair becomes a string.
		char[] source = "{\"a\": 1, \"b\": \"x\"}";
		ts::tree_edit(&tree, edit_at(14, 15, 17), source);
		if (try ts::Tree second = ts::parser_parse_with_old_tree(&parser, &tree, source))
		{
			defer second.release();
			ts::DString sexp = ts::node_sexp(ts::tree_root_node(&second));
			defer sexp.free();
			test::@check(sexp.str_view().contains("string"), "the new value shows up in the tree");
			test::@check(!sexp.str_view().contains("ERROR"), "the text is parsed without an error");
		}
		else
		{
			test::@check(false, "the text is parsed again");
		}
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}
