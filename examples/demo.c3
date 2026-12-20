module demo;

import std::core::dstring;
import std::core::mem;
import std::core::string;
import std::io;
import ts;

fn void print_tree(ts::Node node, int depth)
{
	DString indent;
	indent.init(mem);
	defer indent.free();
	for (int i = 0; i < depth; i++) indent.append_string("  ");
	io::printfn("%s%s [%d..%d]", (String)indent.str_view(), (String)(ts::node_type(node) ?? "<unknown>"), (int)ts::node_start_byte(node), (int)ts::node_end_byte(node));
	sz count = ts::node_child_count(node);
	for (sz i = 0; i < count; i++)
	{
		if (try ts::Node child = ts::node_child(node, i))
		{
			if (try String field = ts::node_field_name_for_child(node, i))
			{
				io::printfn("%s  field %s", (String)indent.str_view(), (String)field);
			}
			print_tree(child, depth + 1);
		}
	}
}

fn void walk_with_cursor(ts::Tree* tree)
{
	io::printn("cursor walk:");
	ts::Cursor cursor;
	cursor.init(tree);
	defer cursor.release();
	DString indent;
	indent.init(mem);
	defer indent.free();
	int depth = 0;
	while (true)
	{
		ts::Node node = cursor.current_node();
		indent.clear();
		for (int i = 0; i < depth; i++) indent.append_string("  ");
		io::printfn("%s%s", (String)indent.str_view(), (String)(ts::node_type(node) ?? "<unknown>"));
		if (cursor.goto_first_child())
		{
			depth++;
			continue;
		}
		while (true)
		{
			if (cursor.goto_next_sibling()) break;
			if (!cursor.goto_parent())
			{
				return;
			}
			depth--;
		}
	}
}

fn void run_query(ts::Node root)
{
	io::printn("query:");
	uint error_offset = 0;
	uint error_type = 0;
	if (try ts::Query query = ts::query_new(ts::json_language(), "(pair key: (string) @key value: (array) @tags)", &error_offset, &error_type))
	{
		defer ts::query_release(&query);
		ts::QueryCursor cursor = ts::query_cursor_new();
		defer ts::query_cursor_release(&cursor);
		ts::query_cursor_exec(&cursor, &query, root);
		ts::QueryMatch match;
		while (ts::query_cursor_next_match(&cursor, &match))
		{
			for (sz i = 0; i < match.capture_count; i++)
			{
				ts::QueryCapture capture = match.captures[i];
				io::printfn("  pattern %d capture %d: %s", (int)match.pattern_index, (int)capture.index, (String)(ts::node_type(capture.node) ?? "<unknown>"));
			}
		}
	}
}

fn void run_c3()
{
	io::printn("");
	io::printn("=== the c3 grammar ===");

	ts::Parser parser;
	parser.init(ts::c3_language());
	defer parser.release();

	char[] source = "module hello;\n\nimport std::io;\n\nfn int main()\n{\n\tio::printn(\"hello\");\n\treturn 0;\n}\n";
	io::printfn("source : %s", (String)source);

	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		ts::DString sexp = ts::node_sexp(root);
		defer sexp.free();
		io::printfn("sexp   : %s", (String)sexp.str_view());
		io::printfn("error  : %s", ts::tree_has_error(&tree) ? "yes" : "no");
	}
}

fn void main()
{
	io::printn("=== c3treesitter demo ===");

	ts::Parser parser;
	parser.init(ts::json_language());
	defer parser.release();

	char[] source = "{\"name\": \"tree-sitter\", \"tags\": [1, 2, true], \"meta\": {\"ok\": null}}";
	io::printfn("source : %s", (String)source);

	if (try ts::Tree tree = parser.parse(source))
	{
		defer tree.release();
		ts::Node root = ts::tree_root_node(&tree);
		ts::DString sexp = ts::node_sexp(root);
		defer sexp.free();
		io::printfn("sexp   : %s", (String)sexp.str_view());
		io::printfn("counts : %d visible descendants, %d named descendants", (int)ts::node_descendant_count(root), (int)ts::node_named_descendant_count(root));
		io::printfn("error  : %s", ts::tree_has_error(&tree) ? "yes" : "no");

		if (try ts::Node found = ts::node_named_descendant_for_byte_range(root, 9, 22))
		{
			io::printfn("bytes 9..22 hold: %s", (String)(ts::node_type(found) ?? "<unknown>"));
		}

		run_query(root);

		io::printn("tree:");
		print_tree(root, 1);

		walk_with_cursor(&tree);
		run_c3();
		return;
	}
	io::printn("the parse produced no tree");
}
