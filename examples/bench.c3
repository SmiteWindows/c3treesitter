<*
 Module bench:

 A small benchmark of the runtime. The program builds a json document,
 parses it a number of times and reports how long that took. It also runs
 a query over the tree so that the query engine is measured as well.
*>
module bench;

import std::core::dstring;
import std::core::mem;
import std::core::string;
import std::io;
import std::time;
import std::time::clock;
import ts;

<*
 The number of objects in the document that the benchmark builds.
*>
const int OBJECT_COUNT = 20000;

<*
 The number of times that the document is parsed.
*>
const int ROUND_COUNT = 10;

<*
 Build the text that the benchmark parses.
*>
fn DString build_document()
{
	DString source;
	source.init(mem);
	source.append_string("[\n");
	for (int i = 0; i < OBJECT_COUNT; i++)
	{
		if (i > 0) source.append_string(",\n");
		source.append_string("  {\"id\": 12345, \"name\": \"an item name\", \"tags\": [1, 2, 3], \"ok\": true, \"nested\": {\"a\": [1, 2, 3]}}");
	}
	source.append_string("\n]\n");
	return source;
}

fn void main()
{
	DString source = build_document();
	defer source.free();
	io::printfn("document : %d bytes, %d objects", (int)source.len(), OBJECT_COUNT);

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	// The first run warms the caches up.
	if (try ts::Tree tree = parser.parse(source.str_view()))
	{
		io::printfn("tree    : %d nodes, %d links", (int)tree.nodes.len(), (int)tree.links.len());
		tree.release();
	}

	Clock start = clock::now();
	usz nodes = 0;
	for (int i = 0; i < ROUND_COUNT; i++)
	{
		if (try ts::Tree tree = parser.parse(source.str_view()))
		{
			defer tree.release();
			ts::Node root = ts::tree_root_node(&tree);
			nodes = (usz)ts::node_descendant_count(root);
		}
	}
	NanoDuration elapsed = start.to_now();
	double seconds = elapsed.to_sec();
	io::printfn("parse    : %d rounds in %d ms (%.3f ms per round)", ROUND_COUNT, (int)elapsed.to_ms(), seconds * 1000.0 / ROUND_COUNT);
	io::printfn("nodes    : %d visible descendants", (int)nodes);
	io::printfn("speed    : %.1f kB/s", (double)source.len() * ROUND_COUNT / seconds / 1000.0);

	// The query engine is measured over the same tree.
	if (try ts::Tree tree = parser.parse(source.str_view()))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		uint error_offset = 0;
		uint error_type = 0;
		if (try ts::Query query = ts::query_new(ts::json_language(), "(pair key: (string) @key value: (array) @tags)", &error_offset, &error_type))
		{
			defer ts::query_release(&query);
			ts::QueryCursor cursor = ts::query_cursor_new();
			defer ts::query_cursor_release(&cursor);
			Clock query_start = clock::now();
			ts::query_cursor_exec(&cursor, &query, root);
			usz matches = 0;
			ts::QueryMatch match;
			while (ts::query_cursor_next_match(&cursor, &match))
			{
				matches++;
			}
			NanoDuration query_elapsed = query_start.to_now();
			io::printfn("query    : %d matches in %d ms", (int)matches, (int)query_elapsed.to_ms());
		}
	}
}
