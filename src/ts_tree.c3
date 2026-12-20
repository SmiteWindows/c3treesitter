<*
 Module ts_tree:

 A finished syntax tree. The tree owns the root node and the text that
 the tree was parsed from.

 All nodes of a tree live in one list, the children of a node are
 indexes into that list. The tree is a value, it must not be copied, a
 copy would share the nodes of the original.
*>
module ts_tree;
import std::collections::list;
import std::core::mem;
import ts_abi;
import ts_language;
import ts_lexer;
import ts_subtree;

<*
 A change of the text that a tree was parsed from. The change replaces
 the bytes between the old end and the new end of the text.
*>
struct InputEdit
{
	uint start_byte;
	uint old_end_byte;
	uint new_end_byte;
	Point start_point;
	Point old_end_point;
	Point new_end_point;
}

<*
 A parsed syntax tree.
*>
struct Tree
{
	ts_language::Language language;
	List{ts_subtree::Subtree} nodes;
	List{sz} links;
	List{char} scanner_states;
	sz root;
	char[] source;
	bool owns_source;
}

<*
 Create an empty tree for a grammar.
*>
fn Tree tree_create(ts_language::Language language, char[] source)
{
	Tree tree;
	tree.language = language;
	tree.nodes.init(mem, 32);
	tree.links.init(mem, 32);
	tree.scanner_states.init(mem, 64);
	tree.root = ts_subtree::NO_NODE;
	tree.source = source;
	tree.owns_source = false;
	return tree;
}

<*
 Give the tree its own copy of the text. The tree releases the copy with
 the rest of its memory.
*>
fn void Tree.set_owned_source(&self, char[] text)
{
	usz size = text.len;
	if (!size) return;
	char* copy = (char*)mem::malloc((sz)size);
	if (!copy) return;
	for (usz i = 0; i < size; i++) copy[i] = text[i];
	self.source = copy[0..size - 1];
	self.owns_source = true;
}

<*
 Release the tree and all of its nodes.
*>
fn void Tree.release(&self)
{
	self.nodes.free();
	self.links.free();
	self.scanner_states.free();
	if (self.owns_source && self.source.ptr)
	{
		mem::free(self.source.ptr);
		self.source = (char[]){};
		self.owns_source = false;
	}
	self.root = ts_subtree::NO_NODE;
}

<*
 Add a leaf node to the tree and return its index.
*>
fn sz Tree.add_leaf(&self, ushort symbol, uint start_byte, uint end_byte, Point start_point, Point end_point)
{
	ts_subtree::Subtree node;
	node.symbol = symbol;
	node.production_id = 0;
	node.extra = false;
	ts_abi::SymbolMetadata metadata = self.language.symbol_metadata(symbol);
	node.visible = metadata.visible;
	node.named = metadata.named;
	node.missing = false;
	node.is_keyword = false;
	node.start_byte = start_byte;
	node.end_byte = end_byte;
	node.start_point = start_point;
	node.end_point = end_point;
	node.first_child = 0;
	node.child_count = 0;
	node.parent = ts_subtree::NO_NODE;
	node.visible_child_count = 0;
	node.named_child_count = 0;
	node.visible_descendant_count = 0;
	node.named_descendant_count = 0;
	node.has_error = symbol == ts_abi::TS_BUILTIN_SYM_ERROR;
	node.scanner_state_offset = 0;
	node.scanner_state_len = 0;
	node.has_changes = false;
	self.nodes.push(node);
	return self.nodes.len() - 1;
}

<*
 Add a node that stands for a token that is missing in the input. The
 node covers no text, it only marks the place where the token should be.
*>
fn sz Tree.add_missing_leaf(&self, ushort symbol, uint byte, Point point)
{
	sz index = self.add_leaf(symbol, byte, byte, point, point);
	ts_subtree::Subtree* node = self.nodes.get_ref(index);
	node.missing = true;
	node.has_error = true;
	return index;
}

<*
 Add a node that holds the given children to the tree and return its
 index. The children are the indexes of the nodes that were added
 before.
*>
fn sz Tree.add_node(&self, ushort symbol, ushort production_id, sz[] children)
{
	sz first_child = self.links.len();
	foreach (sz child : children) self.links.push(child);

	ts_subtree::Subtree node;
	node.symbol = symbol;
	node.production_id = production_id;
	node.extra = false;
	ts_abi::SymbolMetadata metadata = self.language.symbol_metadata(symbol);
	node.visible = metadata.visible;
	node.named = metadata.named;
	node.missing = false;
	node.is_keyword = false;
	node.first_child = first_child;
	node.child_count = children.len;
	node.parent = ts_subtree::NO_NODE;
	node.visible_child_count = 0;
	node.named_child_count = 0;
	node.visible_descendant_count = 0;
	node.named_descendant_count = 0;
	node.has_error = symbol == ts_abi::TS_BUILTIN_SYM_ERROR;
	node.scanner_state_offset = 0;
	node.scanner_state_len = 0;
	node.has_changes = false;

	if (children.len > 0)
	{
		ts_subtree::Subtree first = self.nodes[children[0]];
		ts_subtree::Subtree last = self.nodes[children[children.len - 1]];
		node.start_byte = first.start_byte;
		node.start_point = first.start_point;
		node.end_byte = last.end_byte;
		node.end_point = last.end_point;
	}
	else
	{
		node.start_byte = 0;
		node.start_point = (Point){};
		node.end_byte = 0;
		node.end_point = (Point){};
	}

	sz index = self.nodes.len();
	self.nodes.push(node);
	foreach (sz child : children) self.nodes.get_ref(child).parent = index;
	self.summarize(index);
	return index;
}

<*
 Count the children that the outside world can see. A hidden child hands
 its own visible children to the parent.
*>
fn void Tree.summarize(&self, sz index)
{
	ts_subtree::Subtree* node = self.nodes.get_ref(index);
	ushort* alias_sequence = null;
	if (node.production_id != 0 && self.language.raw.alias_sequences != null)
	{
		ushort* sequences = self.language.raw.alias_sequences;
		alias_sequence = sequences + ((usz)node.production_id * (usz)self.language.max_alias_sequence_length());
	}
	uint visible_count = 0;
	uint named_count = 0;
	uint descendant_count = 0;
	uint named_descendants = 0;
	sz structural_index = 0;
	sz first_child = node.first_child;
	sz child_count = node.child_count;
	for (sz i = 0; i < child_count; i++)
	{
		ts_subtree::Subtree* child = self.nodes.get_ref(self.links[first_child + i]);
		ushort alias_symbol = 0;
		if (!child.extra && child.symbol != 0 && alias_sequence != null)
		{
			alias_symbol = alias_sequence[structural_index];
		}
		if (alias_symbol != 0)
		{
			visible_count++;
			descendant_count += 1 + child.visible_descendant_count;
			if (self.language.symbol_metadata(alias_symbol).named)
			{
				named_count++;
				named_descendants += 1 + child.named_descendant_count;
			}
			else
			{
				named_descendants += child.named_descendant_count;
			}
		}
		else if (child.visible)
		{
			visible_count++;
			descendant_count += 1 + child.visible_descendant_count;
			if (child.named)
			{
				named_count++;
				named_descendants += 1 + child.named_descendant_count;
			}
			else
			{
				named_descendants += child.named_descendant_count;
			}
		}
		else if (child.child_count > 0)
		{
			visible_count += child.visible_child_count;
			named_count += child.named_child_count;
			descendant_count += child.visible_descendant_count;
			named_descendants += child.named_descendant_count;
		}
		if (child.has_error) node.has_error = true;
		if (!child.extra) structural_index++;
	}
	node.visible_child_count = visible_count;
	node.named_child_count = named_count;
	node.visible_descendant_count = descendant_count;
	node.named_descendant_count = named_descendants;
}

<*
 Move a point with the text that the change made.
*>
fn Point shift_point(Point point, InputEdit edit)
{
	if (point.row > edit.old_end_point.row)
	{
		point.row = point.row - edit.old_end_point.row + edit.new_end_point.row;
	}
	else if (point.row == edit.old_end_point.row && point.column >= edit.old_end_point.column)
	{
		point.column = point.column - edit.old_end_point.column + edit.new_end_point.column;
	}
	return point;
}

<*
 Tell the tree that the text changed. The ranges of the nodes that the
 change touches are moved, the nodes that the change touches are marked
 as changed. A node that the change does not touch keeps its text and can
 be used again when the text is parsed a second time.

 The text of the tree is the new text, the caller owns it.

 @require self.root != ts_subtree::NO_NODE : "The tree must hold a root"
*>
fn void Tree.edit(&self, InputEdit edit, char[] source)
{
	self.source = source;
	if (self.root == ts_subtree::NO_NODE) return;
	self.edit_node(self.root, edit);
}

<*
 Move the ranges of one node and of the nodes below it. The walk keeps its
 own stack, a tree that is very deep does not use the stack of the machine.
*>
fn void Tree.edit_node(&self, sz index, InputEdit edit)
{
	List{sz} stack;
	stack.init(mem, 32);
	defer stack.free();
	stack.push(index);
	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		sz current = stack.get_ref(top)[0];
		stack.remove_at(top);
		ts_subtree::Subtree* node = self.nodes.get_ref(current);
		if (node.end_byte <= edit.start_byte) continue;
		if (node.start_byte >= edit.old_end_byte)
		{
			// The node lies behind the change, it moves with the text.
			node.start_byte = node.start_byte - edit.old_end_byte + edit.new_end_byte;
			node.end_byte = node.end_byte - edit.old_end_byte + edit.new_end_byte;
			node.start_point = shift_point(node.start_point, edit);
			node.end_point = shift_point(node.end_point, edit);
			continue;
		}
		// The node touches the change, it and the nodes below it are changed.
		node.has_changes = true;
		for (sz i = 0; i < node.child_count; i++)
		{
			stack.push(self.links[node.first_child + i]);
		}
		// The text of the node before the change stays where it is, the
		// text behind the change moves with it. When the change starts
		// before the node the node begins where the new text ends.
		if (edit.start_byte < node.start_byte)
		{
			node.start_byte = edit.new_end_byte;
			node.start_point = edit.new_end_point;
		}
		if (node.end_byte > edit.old_end_byte)
		{
			node.end_byte = node.end_byte - edit.old_end_byte + edit.new_end_byte;
			node.end_point = shift_point(node.end_point, edit);
		}
		else
		{
			// The change covers the end of the node, the node ends where
			// the new text ends.
			node.end_byte = edit.new_end_byte;
			node.end_point = edit.new_end_point;
		}
	}
}

<*
 Put the state of the external scanner into the tree and return the place
 where it starts. The state belongs to the tree, it is released with it.
*>
fn usz Tree.add_scanner_state(&self, char[] state)
{
	usz offset = (usz)self.scanner_states.len();
	foreach (char byte : state) self.scanner_states.push(byte);
	return offset;
}

<*
 The state of the external scanner that a node holds, the slice is empty
 when the node holds no state.
*>
fn char[] Tree.scanner_state(&self, sz index)
{
	ts_subtree::Subtree* node = self.nodes.get_ref(index);
	if (!node.scanner_state_len) return (char[]){};
	char[] all = self.scanner_states.array_view();
	return all[node.scanner_state_offset .. node.scanner_state_offset + node.scanner_state_len - 1];
}

<*
 True when the tree holds an error. The flag of the root holds it, the
 tree keeps it up to date when a node is added.
*>
fn bool Tree.has_error(&self)
{
	if (self.root == ts_subtree::NO_NODE) return false;
	return self.nodes.get_ref(self.root).has_error;
}

<*
 The number of nodes that the outside world can see in the tree. The count
 of the root holds it, the tree keeps it up to date when a node is added.
*>
fn uint Tree.visible_node_count(&self)
{
	if (self.root == ts_subtree::NO_NODE) return 0;
	return self.nodes.get_ref(self.root).visible_descendant_count + 1;
}

<*
 The position of a byte offset in the source text of the tree. The
 column counts bytes.
*>
fn Point tree_point_at(ts_tree::Tree* tree, uint byte)
{
	Point result;
	result.row = 0;
	result.column = 0;
	usz length = (usz)tree.source.len;
	for (usz i = 0; i < (usz)byte && i < length; i++)
	{
		if (tree.source[i] == '\n')
		{
			result.row++;
			result.column = 0;
		}
		else
		{
			result.column++;
		}
	}
	return result;
}
