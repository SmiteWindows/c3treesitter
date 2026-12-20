<*
 Module test_input:

 The tests of the input callback. The parser does not need the whole text
 at once, it asks the callback for the next piece of it.
*>
module test_input;
import std::core::string;
import std::core::test;
import ts;

<*
 A source of text that hands the text to the parser in small pieces.
*>
struct Chunked
{
	char[] text;
	uint chunk;
}

fn char* chunked_read(void* payload, uint byte_index, ts::Point position, uint* bytes_read)
{
	Chunked* state = (Chunked*)payload;
	(void)position;
	if ((usz)byte_index >= state.text.len)
	{
		*bytes_read = 0;
		return null;
	}
	usz left = state.text.len - (usz)byte_index;
	uint size = state.chunk;
	if ((usz)size > left) size = (uint)left;
	*bytes_read = size;
	return state.text.ptr + byte_index;
}

<*
 Parse a text that the callback hands over in pieces of the given size.
*>
fn ts::Tree? parse_in_chunks(char[] text, uint chunk, uint encoding)
{
	Chunked state;
	state.text = text;
	state.chunk = chunk;
	ts::Input input;
	input.payload = &state;
	input.read = &chunked_read;
	input.encoding = encoding;
	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();
	return parser.parse_input(&input);
}

fn void test_parse_with_input_callback() @test
{
	if (try ts::Tree tree = parse_in_chunks("{\"a\": [1, 2]}", 3, ts::INPUT_ENCODING_UTF8))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		test::@check(sexp.str_view().contains("array"), "the array shows up in the tree");
		test::@check(sexp.str_view().contains("pair"), "the pair shows up in the tree");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_parse_with_one_byte_chunks() @test
{
	if (try ts::Tree tree = parse_in_chunks("{\"a\": 1}", 1, ts::INPUT_ENCODING_UTF8))
	{
		defer tree.release();
		ts::DString sexp = ts::node_sexp(ts::tree_root_node(&tree));
		defer sexp.free();
		test::@check(sexp.str_view().contains("number"), "the number shows up in the tree");
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_input_callback_keeps_the_positions() @test
{
	if (try ts::Tree tree = parse_in_chunks("{\n  \"a\": 1\n}", 4, ts::INPUT_ENCODING_UTF8))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		test::eq(0, (int)root.start_point().row);
		test::eq(2, (int)root.end_point().row);
	}
	else
	{
		test::@check(false, "the text is parsed");
	}
}

fn void test_utf16_input_is_refused() @test
{
	bool refused = false;
	if (try ts::Tree tree = parse_in_chunks("{}", 2, ts::INPUT_ENCODING_UTF16LE))
	{
		(void)tree;
	}
	else
	{
		refused = true;
	}
	test::@check(refused, "the runtime reads utf8 only");
}
