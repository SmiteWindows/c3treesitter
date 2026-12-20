<*
 Module test_node_api:

 The tests of the node api that looks for a node by a place in the text.
*>
module test_node_api;
import std::core::string;
import std::core::test;
import ts;

<*
 The smallest node that spans a point range is the node that holds the
 place.
*>
fn void test_descendant_for_point_range() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		// The number stands at byte 6.
		ts::Point start = (ts::Point){ .row = 0, .column = 6 };
		ts::Point end = (ts::Point){ .row = 0, .column = 6 };
		if (try ts::Node node = ts::node_descendant_for_point_range(root, start, end))
		{
			test::@check(ts::node_start_byte(node) == 6, "the node stands at the place");
			test::@check(ts::node_end_byte(node) == 7, "the node holds the number");
		}
		else
		{
			test::@check(false, "the node is found");
		}
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

<*
 The smallest named node that spans a point range is found as well.
*>
fn void test_named_descendant_for_point_range() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		ts::Point start = (ts::Point){ .row = 0, .column = 6 };
		ts::Point end = (ts::Point){ .row = 0, .column = 6 };
		if (try ts::Node node = ts::node_named_descendant_for_point_range(root, start, end))
		{
			test::@check(ts::node_is_named(node), "the node has a name of its own");
			test::@check(ts::node_start_byte(node) == 6, "the node stands at the place");
		}
		else
		{
			test::@check(false, "the node is found");
		}
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

<*
 The first child that stands at or behind a byte is found.
*>
fn void test_first_child_for_byte() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		if (try ts::Node object = ts::node_child(root, 0))
		{
			// The object holds a brace, a pair and a brace.
			if (try ts::Node first = ts::node_first_child_for_byte(object, 0))
			{
				test::@check(ts::node_start_byte(first) == 0, "the first child stands at the start");
			}
			else
			{
				test::@check(false, "the first child is found");
			}
			if (try ts::Node pair = ts::node_first_named_child_for_byte(object, 0))
			{
				test::@check(ts::node_start_byte(pair) == 1, "the first named child is the pair");
			}
			else
			{
				test::@check(false, "the first named child is found");
			}
		}
		else
		{
			test::@check(false, "the object is found");
		}
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}
