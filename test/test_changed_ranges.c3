<*
 Module test_changed_ranges:

 The tests of the ranges that two trees do not agree on. The old tree is
 told about the change first, the new tree is the tree that was parsed
 from the changed text.
*>
module test_changed_ranges;
import std::collections::list;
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

<*
 Two trees that hold the same text do not differ anywhere.
*>
fn void test_two_equal_trees_have_no_changed_ranges() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree tree = parser.parse("{\"a\": 1}"))
	{
		defer tree.release();
		List{ts::Range} ranges = ts::tree_get_changed_ranges(&tree, &tree);
		defer ranges.free();
		test::@check(ranges.len() == 0, "two equal trees do not differ");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

<*
 A value that changed is the only part of the text that the trees do not
 agree on.
*>
fn void test_changed_ranges_of_a_changed_value() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree old_tree = parser.parse("{\"a\": 1, \"b\": 2}"))
	{
		defer old_tree.release();
		char[] source = "{\"a\": 1, \"b\": 3}";
		ts::tree_edit(&old_tree, edit_at(14, 15, 15), source);
		if (try ts::Tree new_tree = parser.parse(source))
		{
			defer new_tree.release();
			List{ts::Range} ranges = ts::tree_get_changed_ranges(&old_tree, &new_tree);
			defer ranges.free();
			test::@check(ranges.len() == 1, "only the changed value shows up");
			if (ranges.len() == 1)
			{
				ts::Range range = ranges.get_ref(0)[0];
				test::@check(range.start_byte == 14, "the range starts at the value");
				test::@check(range.end_byte == 15, "the range ends at the value");
			}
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

<*
 A pair that was added is the only part of the text that the trees do not
 agree on.
*>
fn void test_changed_ranges_of_an_added_pair() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree old_tree = parser.parse("{\"a\": 1}"))
	{
		defer old_tree.release();
		char[] source = "{\"a\": 1, \"b\": 2}";
		ts::tree_edit(&old_tree, edit_at(7, 7, 15), source);
		if (try ts::Tree new_tree = parser.parse(source))
		{
			defer new_tree.release();
			List{ts::Range} ranges = ts::tree_get_changed_ranges(&old_tree, &new_tree);
			defer ranges.free();
			// The text that was added is a comma and a pair, the two of
			// them are two ranges of their own.
			test::@check(ranges.len() == 2, "the added text shows up");
			if (ranges.len() == 2)
			{
				ts::Range first = ranges.get_ref(0)[0];
				ts::Range second = ranges.get_ref(1)[0];
				test::@check(first.start_byte == 7, "the first range starts at the comma");
				test::@check(first.end_byte == 8, "the first range ends at the comma");
				test::@check(second.start_byte == 9, "the second range starts at the pair");
				test::@check(second.end_byte == 15, "the second range ends at the pair");
			}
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

<*
 A pair that was taken away leaves no text behind, the text around it
 still holds.
*>
fn void test_changed_ranges_of_a_removed_pair() @test
{
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	if (try ts::Tree old_tree = parser.parse("{\"a\": 1, \"b\": 2}"))
	{
		defer old_tree.release();
		char[] source = "{\"a\": 1}";
		ts::tree_edit(&old_tree, edit_at(7, 15, 7), source);
		if (try ts::Tree new_tree = parser.parse(source))
		{
			defer new_tree.release();
			List{ts::Range} ranges = ts::tree_get_changed_ranges(&old_tree, &new_tree);
			defer ranges.free();
			// The text that was taken away is not in the new text, there
			// is nothing left that has to be marked again.
			test::@check(ranges.len() == 0, "the taken away text holds no range");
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
