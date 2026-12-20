<*
 Module ts_subtree:

 The nodes of a syntax tree. A node knows the bytes it covers, the
 children it holds and how many of those children are visible for the
 outside world.

 A node is a plain value. The tree keeps all of its nodes in one list and
 the children of a node are indexes into that list, so the tree never has
 to allocate a node on its own.
*>
module ts_subtree;
import ts_abi;
import ts_lexer;

<*
 The index that marks the absence of a node.
*>
const sz NO_NODE = -1;

<*
 One node of the syntax tree.
*>
struct Subtree
{
	ushort symbol;
	ushort production_id;
	bool extra;
	bool visible;
	bool named;
	bool missing;
	bool is_keyword;
	uint start_byte;
	uint end_byte;
	Point start_point;
	Point end_point;
	sz first_child;
	sz child_count;
	sz parent;
	uint visible_child_count;
	uint named_child_count;
	uint visible_descendant_count;
	uint named_descendant_count;
	bool has_error;
	usz scanner_state_offset;
	uint scanner_state_len;
	bool has_changes;
}
