module test_deep;
import std::core::dstring;
import std::core::mem;
import std::core::string;
import std::core::test;
import ts;

<*
 The number of levels that the deep array holds. A tree that is this deep
 does not fit on the stack of the machine, the runtime has to walk it with
 a stack of its own.
*>
const int DEEP_LEVELS = 20000;

<*
 The number of items that the wide array holds. The items of an array
 stand in a chain that is one link deep for every item.
*>
const int WIDE_ITEMS = 20000;

<*
 Build a text that holds an array that is DEEP_LEVELS deep. The deepest
 array holds two numbers.
*>
fn ts::DString deep_array()
{
	ts::DString source;
	source.init(mem);
	for (int i = 0; i < DEEP_LEVELS; i++) source.append_char('[');
	source.append_string("1,2");
	for (int i = 0; i < DEEP_LEVELS; i++) source.append_char(']');
	return source;
}

<*
 Build a text that holds an array that is WIDE_ITEMS wide.
*>
fn ts::DString wide_array()
{
	ts::DString source;
	source.init(mem);
	source.append_char('[');
	for (int i = 0; i < WIDE_ITEMS; i++)
	{
		if (i > 0) source.append_char(',');
		source.appendf("%d", i);
	}
	source.append_char(']');
	return source;
}

<*
 A tree that is very deep is parsed without an error and every node of it
 is in the tree.
*>
fn void test_deep_tree_is_parsed() @test
{
	ts::DString source = deep_array();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	ts::Tree tree = (ts::Tree){};
	if (try ts::Tree parsed = parser.parse(source.str_view()))
	{
		tree = parsed;
	}
	defer tree.release();

	test::@check(!ts::tree_has_error(&tree), "the deep document has no error");
	ts::Node root = ts::tree_root_node(&tree);
	test::@check(ts::node_named_descendant_count(root) == (sz)(DEEP_LEVELS + 2), "the tree holds every node of the document");
}

<*
 The s expression of a tree that is very deep is written out, the walk
 uses a stack of its own.
*>
fn void test_deep_tree_writes_its_s_expression() @test
{
	ts::DString source = deep_array();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	ts::Tree tree = (ts::Tree){};
	if (try ts::Tree parsed = parser.parse(source.str_view()))
	{
		tree = parsed;
	}
	defer tree.release();

	ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
	defer sexp.free();

	test::@check(sexp.str_view().count("(array") == (sz)DEEP_LEVELS, "the s expression holds every array");
	test::@check(sexp.str_view().count("(number") == 2, "the s expression holds the numbers");
	test::@check(sexp.str_view().starts_with("(document (array"), "the s expression starts with the document");
	test::@check(sexp.str_view().ends_with("))"), "the s expression ends with the document");
}

<*
 A query runs over a tree that is very deep, the walk over the tree uses
 a stack of its own.
*>
fn void test_deep_tree_answers_a_query() @test
{
	ts::DString source = deep_array();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	ts::Tree tree = (ts::Tree){};
	if (try ts::Tree parsed = parser.parse(source.str_view()))
	{
		tree = parsed;
	}
	defer tree.release();

	uint error_offset = 0;
	uint error_type = 0;
	if (try ts::Query query = ts::query_new(ts::json_language(), "(array) @a", &error_offset, &error_type))
	{
		defer ts::query_release(&query);
		ts::QueryCursor cursor = ts::query_cursor_new();
		defer ts::query_cursor_release(&cursor);

		ts::query_cursor_exec(&cursor, &query, ts::tree_root_node(&tree));
		int matches = 0;
		ts::QueryMatch match;
		while (ts::query_cursor_next_match(&cursor, &match))
		{
			matches++;
		}
		test::@check(matches == DEEP_LEVELS, "the query finds every array");
	}
	else
	{
		test::@check(false, "the query is built");
	}
}

<*
 The children of a wide array are found, the chain that holds them is one
 link deep for every item.
*>
fn void test_wide_tree_finds_its_children() @test
{
	ts::DString source = wide_array();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	ts::Tree tree = (ts::Tree){};
	if (try ts::Tree parsed = parser.parse(source.str_view()))
	{
		tree = parsed;
	}
	defer tree.release();

	ts::Node root = ts::tree_root_node(&tree);
	test::@check(ts::node_child_count(root) == 1, "the document holds one array");

	if (try ts::Node array = ts::node_child(root, 0))
	{
		test::@check(ts::node_named_child_count(array) == (sz)WIDE_ITEMS, "the array holds every item");
		if (try ts::Node first = ts::node_named_child(array, 0))
		{
			if (try ts::Node last = ts::node_named_child(array, (sz)(WIDE_ITEMS - 1)))
			{
				test::@check(ts::node_start_byte(first) == 1, "the first item stands at the start of the array");
				test::@check(ts::node_start_byte(last) > ts::node_start_byte(first), "the last item stands behind the first one");

				// The item that follows the last one stands inside the
				// chain that holds the items, the walk over that chain
				// uses a stack of its own.
				if (try ts::Node after = ts::node_next_sibling(last))
				{
					test::@check(ts::node_start_byte(after) == ts::node_end_byte(last), "the item after the last one stands at its end");
				}
				else
				{
					test::@check(false, "the item after the last one is found");
				}

				// The item that comes before the first one stands inside
				// the same chain.
				if (try ts::Node before = ts::node_prev_sibling(first))
				{
					test::@check(ts::node_end_byte(before) == ts::node_start_byte(first), "the item before the first one stands at its start");
				}
				else
				{
					test::@check(false, "the item before the first one is found");
				}
			}
			else
			{
				test::@check(false, "the last item is found");
			}
		}
		else
		{
			test::@check(false, "the first item is found");
		}
	}
	else
	{
		test::@check(false, "the array is found");
	}
}

<*
 A tree that is very deep can be told about a change, the walk over the
 tree uses a stack of its own.
*>
fn void test_deep_tree_survives_an_edit() @test
{
	ts::DString source = deep_array();
	defer source.free();

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	ts::Tree tree = (ts::Tree){};
	if (try ts::Tree parsed = parser.parse(source.str_view()))
	{
		tree = parsed;
	}
	defer tree.release();

	// The first number of the deepest array becomes a longer number.
	uint start = (uint)(DEEP_LEVELS * 2);
	ts::InputEdit edit;
	edit.start_byte = start;
	edit.old_end_byte = start + 1;
	edit.new_end_byte = start + 3;
	edit.start_point = (ts::Point){ .row = 0, .column = start };
	edit.old_end_point = (ts::Point){ .row = 0, .column = start + 1 };
	edit.new_end_point = (ts::Point){ .row = 0, .column = start + 3 };
	ts::tree_edit(&tree, edit, source.str_view());

	test::@check(!ts::tree_has_error(&tree), "the changed document still has no error");
}
