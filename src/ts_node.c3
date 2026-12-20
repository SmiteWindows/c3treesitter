<*
 Module ts_node:

 The node API of the runtime. A node points at a subtree of a tree, the
 children that the outside world can see are computed from the visibility
 flags of the symbols, the aliases of the production and the field map of
 the production.

 A node is a handle, it names the tree and the node inside that tree. A
 node that does not exist is empty, the queries of this module answer
 with an empty optional instead of a null handle.
*>
module ts_node;
import std::collections::list;
import std::core::dstring;
import std::core::mem;
import std::core::string;
import ts_abi;
import ts_language;
import ts_lexer;
import ts_subtree;
import ts_tree;

<*
 A node of a syntax tree.
*>
struct Node
{
	ts_tree::Tree* tree;
	sz index;
	ushort alias_symbol;
}

<*
 An empty node, it is returned when there is nothing to return.
*>
fn Node node_null() => (Node){};

<*
 True when the handle points at a node.
*>
fn bool Node.is_null(&self) => !self.tree || self.index == ts_subtree::NO_NODE;

<*
 The subtree that the handle points at.
*>
fn ts_subtree::Subtree* Node.subtree(&self)
{
	return self.tree.nodes.get_ref(self.index);
}

<*
 The symbol of a node, an alias replaces the symbol of the subtree.
*>
fn ushort Node.symbol(&self)
{
	if (self.alias_symbol != 0) return self.alias_symbol;
	return self.subtree().symbol;
}

<*
 The name of the type of a node. The text stays owned by the grammar.
*>
fn String? Node.type(&self)
{
	return self.tree.language.symbol_name(self.symbol());
}

fn uint Node.start_byte(&self) => self.subtree().start_byte;

fn uint Node.end_byte(&self) => self.subtree().end_byte;

fn Point Node.start_point(&self) => self.subtree().start_point;

fn Point Node.end_point(&self) => self.subtree().end_point;

fn bool Node.is_extra(&self) => self.subtree().extra;

fn bool Node.is_error(&self)
{
	ushort symbol = self.subtree().symbol;
	return symbol == ts_abi::TS_BUILTIN_SYM_ERROR || symbol == ts_abi::TS_BUILTIN_SYM_ERROR_REPEAT;
}

<*
 True when the node stands for a token that is missing in the input.
*>
fn bool Node.is_missing(&self) => self.subtree().missing;

<*
 True when the node has a name of its own, anonymous tokens do not.
*>
fn bool Node.is_named(&self)
{
	if (self.alias_symbol != 0) return self.tree.language.symbol_metadata(self.alias_symbol).named;
	return self.subtree().named;
}

<*
 True when the node can be seen from the outside, hidden nodes cannot.
*>
fn bool Node.is_visible(&self)
{
	if (self.alias_symbol != 0) return true;
	return self.subtree().visible;
}

<*
 The root node of a tree.
*>
fn Node tree_root_node(ts_tree::Tree* tree)
{
	return (Node){ .tree = tree, .index = tree.root, .alias_symbol = 0 };
}

<*
 Walks the children of a node, the alias of every child is filled in from
 the production of the parent.
*>
struct ChildIterator
{
	ts_tree::Tree* tree;
	sz parent_index;
	sz position;
	sz structural_index;
	ushort* alias_sequence;
	Node node;
}

fn ChildIterator Node.iterator(&self)
{
	ChildIterator result;
	result.tree = self.tree;
	result.parent_index = self.index;
	result.position = 0;
	result.structural_index = 0;
	result.alias_sequence = null;
	result.node = node_null();
	ts_subtree::Subtree* parent = self.subtree();
	if (parent.production_id != 0 && self.tree.language.raw.alias_sequences != null)
	{
		ushort* sequences = self.tree.language.raw.alias_sequences;
		result.alias_sequence = sequences + ((usz)parent.production_id * (usz)self.tree.language.max_alias_sequence_length());
	}
	return result;
}

fn bool ChildIterator.next(&self)
{
	ts_subtree::Subtree* parent = self.tree.nodes.get_ref(self.parent_index);
	if (self.position >= parent.child_count) return false;
	sz child_index = self.tree.links[parent.first_child + self.position];
	ts_subtree::Subtree* child = self.tree.nodes.get_ref(child_index);
	ushort alias_symbol = 0;
	if (!child.extra)
	{
		if (self.alias_sequence != null) alias_symbol = self.alias_sequence[self.structural_index];
		self.structural_index++;
	}
	self.node = (Node){ .tree = self.tree, .index = child_index, .alias_symbol = alias_symbol };
	self.position++;
	return true;
}

<*
 True when a node shows up in the child list of its parent.
*>
fn bool Node.is_relevant(&self, bool include_anonymous)
{
	if (include_anonymous) return self.subtree().visible || self.alias_symbol != 0;
	if (self.alias_symbol != 0) return self.tree.language.symbol_metadata(self.alias_symbol).named;
	return self.subtree().visible && self.subtree().named;
}

<*
 The number of children of a node that show up in the child list.
*>
fn uint Node.relevant_child_count(&self, bool include_anonymous)
{
	if (self.subtree().child_count == 0) return 0;
	if (include_anonymous) return self.subtree().visible_child_count;
	return self.subtree().named_child_count;
}

<*
 The number of children of a node, anonymous tokens are included.
*>
fn sz Node.child_count(&self) => (sz)self.subtree().visible_child_count;

<*
 The number of named children of a node.
*>
fn sz Node.named_child_count(&self) => (sz)self.subtree().named_child_count;

<*
 The child at the given index, anonymous tokens are included.
*>
fn Node? Node.child(&self, sz index)
{
	Node result = *self;
	bool did_descend = true;
	while (did_descend)
	{
		did_descend = false;
		sz seen = 0;
		ChildIterator it = result.iterator();
		while (it.next())
		{
			Node child = it.node;
			if (child.is_relevant(true))
			{
				if (seen == index) return child;
				seen++;
			}
			else
			{
				sz grandchild_index = index - seen;
				uint grandchild_count = child.relevant_child_count(true);
				if (grandchild_index < grandchild_count)
				{
					did_descend = true;
					result = child;
					index = grandchild_index;
					break;
				}
				seen += grandchild_count;
			}
		}
	}
	return NOT_FOUND~;
}

<*
 The named child at the given index.
*>
fn Node? Node.named_child(&self, sz index)
{
	Node result = *self;
	bool did_descend = true;
	while (did_descend)
	{
		did_descend = false;
		sz seen = 0;
		ChildIterator it = result.iterator();
		while (it.next())
		{
			Node child = it.node;
			if (child.is_relevant(false))
			{
				if (seen == index) return child;
				seen++;
			}
			else
			{
				sz grandchild_index = index - seen;
				uint grandchild_count = child.relevant_child_count(false);
				if (grandchild_index < grandchild_count)
				{
					did_descend = true;
					result = child;
					index = grandchild_index;
					break;
				}
				seen += grandchild_count;
			}
		}
	}
	return NOT_FOUND~;
}

<*
 The children of a node that the outside world can see, in the order of
 the text. A hidden child hands its own visible children to the parent,
 the list holds them in the place of that child.

 The walk keeps its own stack, a tree that is very deep does not use the
 stack of the machine.
*>
fn void Node.visible_children(&self, List{Node}* out)
{
	List{ChildIterator} scratch;
	scratch.init(mem, 16);
	defer scratch.free();
	self.visible_children_with(out, &scratch);
}

<*
 The children of a node that the outside world can see. The caller gives
 the walk a buffer that it uses again and again, the walk does not make a
 new one for every node that it walks over.
*>
fn void Node.visible_children_with(&self, List{Node}* out, List{ChildIterator}* scratch)
{
	scratch.clear();
	scratch.push(self.iterator());
	while (scratch.len())
	{
		sz top = (sz)scratch.len() - 1;
		ChildIterator* it = scratch.get_ref(top);
		if (!it.next())
		{
			scratch.remove_at(top);
			continue;
		}
		Node child = it.node;
		if (child.is_relevant(true))
		{
			out.push(child);
			continue;
		}
		if (child.relevant_child_count(true) > 0)
		{
			scratch.push(child.iterator());
		}
	}
}

<*
 The first visible node inside a node, used to find the sibling of a node
 that sits inside a hidden node.
*>
fn Node? first_visible_descendant(Node node)
{
	Node result = node;
	while (true)
	{
		bool found = false;
		ChildIterator it = result.iterator();
		while (it.next())
		{
			Node child = it.node;
			if (child.is_relevant(true))
			{
				return child;
			}
			if (child.relevant_child_count(true) > 0)
			{
				result = child;
				found = true;
				break;
			}
		}
		if (!found) return NOT_FOUND~;
	}
}

<*
 The parent of a node, the closest visible ancestor.
*>
fn Node? Node.parent(&self)
{
	sz index = self.subtree().parent;
	while (index != ts_subtree::NO_NODE)
	{
		ts_subtree::Subtree* candidate = self.tree.nodes.get_ref(index);
		if (candidate.visible) return (Node){ .tree = self.tree, .index = index, .alias_symbol = 0 };
		index = candidate.parent;
	}
	return NOT_FOUND~;
}

<*
 True when the target sits somewhere below the node.
*>
fn bool is_descendant(ts_tree::Tree* tree, sz node, sz target)
{
	sz current = target;
	while (current != ts_subtree::NO_NODE)
	{
		if (current == node) return true;
		current = tree.nodes.get_ref(current).parent;
	}
	return false;
}

<*
 One step of the walk over the children of a node. The walk keeps its own
 stack, a tree that is very deep does not use the stack of the machine.
*>
struct VisibleStep
{
	ChildIterator iterator;
	bool found;
	bool has_result;
	Node result;
}

<*
 The last visible node inside a node, used to find the sibling of a node
 that sits inside a hidden node. The walk keeps its own stack, a tree that
 is very deep does not use the stack of the machine.
*>
fn Node? last_visible_descendant(Node node)
{
	List{ChildIterator} stack;
	stack.init(mem, 16);
	defer stack.free();
	Node? result = NOT_FOUND~;
	stack.push(node.iterator());
	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		ChildIterator* it = stack.get_ref(top);
		if (!it.next())
		{
			stack.remove_at(top);
			continue;
		}
		Node child = it.node;
		if (child.is_relevant(true))
		{
			result = child;
			continue;
		}
		if (child.subtree().visible_child_count > 0)
		{
			stack.push(child.iterator());
		}
	}
	return result;
}

<*
 The next visible node after the target, looking at the children of the
 given parent. The walk keeps its own stack, a tree that is very deep does
 not use the stack of the machine.
*>
fn Node? next_visible_after(Node parent, sz target)
{
	List{VisibleStep} stack;
	stack.init(mem, 16);
	defer stack.free();
	stack.push((VisibleStep){ .iterator = parent.iterator(), .found = false, .has_result = false, .result = node_null() });
	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		VisibleStep* step = stack.get_ref(top);
		if (!step.iterator.next())
		{
			// The children of this node hold no node after the target, the
			// parent continues behind the child that it holds.
			stack.remove_at(top);
			if (stack.len())
			{
				sz above = (sz)stack.len() - 1;
				stack.get_ref(above).found = true;
			}
			continue;
		}
		Node child = step.iterator.node;
		if (!step.found)
		{
			if (child.index == target)
			{
				step.found = true;
				continue;
			}
			if (is_descendant(child.tree, child.index, target))
			{
				// The target sits inside this child, the next visible node
				// can be inside it as well.
				stack.push((VisibleStep){ .iterator = child.iterator(), .found = false, .has_result = false, .result = node_null() });
				continue;
			}
			continue;
		}
		if (child.is_relevant(true)) return child;
		if (try Node inner = first_visible_descendant(child)) return inner;
	}
	return NOT_FOUND~;
}

<*
 The visible node before the target, looking at the children of the given
 parent. The walk keeps its own stack, a tree that is very deep does not
 use the stack of the machine.
*>
fn Node? prev_visible_before(Node parent, sz target)
{
	List{VisibleStep} stack;
	stack.init(mem, 16);
	defer stack.free();
	Node? answer = NOT_FOUND~;
	stack.push((VisibleStep){ .iterator = parent.iterator(), .found = false, .has_result = false, .result = node_null() });
	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		VisibleStep* step = stack.get_ref(top);
		if (!step.iterator.next())
		{
			VisibleStep finished = *step;
			stack.remove_at(top);
			if (!stack.len())
			{
				// The walk is done, the result of the first step is the
				// answer.
				if (finished.has_result) answer = finished.result;
				break;
			}
			if (finished.has_result) return finished.result;
			// The child holds no node before the target, the parent
			// continues behind the child that it holds.
			sz above = (sz)stack.len() - 1;
			stack.get_ref(above).found = true;
			continue;
		}
		Node child = step.iterator.node;
		if (step.found) continue;
		if (child.index == target)
		{
			step.found = true;
			continue;
		}
		if (is_descendant(child.tree, child.index, target))
		{
			stack.push((VisibleStep){ .iterator = child.iterator(), .found = false, .has_result = false, .result = node_null() });
			continue;
		}
		if (child.is_relevant(true))
		{
			step.result = child;
			step.has_result = true;
		}
		else if (child.subtree().visible_child_count > 0)
		{
			if (try Node inner = last_visible_descendant(child))
			{
				step.result = inner;
				step.has_result = true;
			}
		}
	}
	return answer;
}

<*
 The next sibling of a node.
*>
fn Node? Node.next_sibling(&self)
{
	if (try Node parent = self.parent()) return next_visible_after(parent, self.index);
	return NOT_FOUND~;
}

<*
 The previous sibling of a node.
*>
fn Node? Node.prev_sibling(&self)
{
	if (try Node parent = self.parent()) return prev_visible_before(parent, self.index);
	return NOT_FOUND~;
}

<*
 True when the node or one of its children holds an error.
*>
fn bool Node.has_error(&self) => self.subtree().has_error;

<*
 The number of visible nodes below the node, the node itself is not
 counted.
*>
fn sz Node.descendant_count(&self) => (sz)self.subtree().visible_descendant_count;

<*
 The number of named nodes below the node, the node itself is not counted.
*>
fn sz Node.named_descendant_count(&self) => (sz)self.subtree().named_descendant_count;

<*
 The symbol of the node without the alias that the production may give
 to it.
*>
fn ushort Node.grammar_symbol(&self) => self.subtree().symbol;

<*
 The name of the symbol of the node without the alias.
*>
fn String? Node.grammar_type(&self) => self.tree.language.symbol_name(self.subtree().symbol);

<*
 True when both handles point at the same node of the same tree.
*>
fn bool Node.eq(&self, Node other) => self.index == other.index && self.tree == other.tree;

<*
 The child that holds the given byte range, empty when there is none.
*>
fn Node? Node.child_containing_range(&self, uint start_byte, uint end_byte)
{
	List{Node} children;
	children.init(mem, 8);
	defer children.free();
	self.visible_children(&children);
	foreach (Node child : children.array_view())
	{
		if (child.start_byte() <= start_byte && child.end_byte() >= end_byte) return child;
	}
	return NOT_FOUND~;
}

<*
 The smallest node that spans the given byte range.
*>
fn Node? Node.descendant_for_byte_range(&self, uint start_byte, uint end_byte)
{
	Node result = *self;
	while (true)
	{
		if (try Node child = result.child_containing_range(start_byte, end_byte))
		{
			result = child;
			continue;
		}
		return result;
	}
}

<*
 The child that holds the given point range, empty when there is none.
*>
fn Node? Node.child_containing_point_range(&self, Point start_point, Point end_point)
{
	List{Node} children;
	children.init(mem, 8);
	defer children.free();
	self.visible_children(&children);
	foreach (Node child : children.array_view())
	{
		if (ts_lexer::point_at_or_before(child.start_point(), start_point)
			&& ts_lexer::point_at_or_after(child.end_point(), end_point)) return child;
	}
	return NOT_FOUND~;
}

<*
 The smallest node that spans the given point range.
*>
fn Node? Node.descendant_for_point_range(&self, Point start_point, Point end_point)
{
	Node result = *self;
	while (true)
	{
		if (try Node child = result.child_containing_point_range(start_point, end_point))
		{
			result = child;
			continue;
		}
		return result;
	}
}

<*
 The smallest named node that spans the given point range.
*>
fn Node? Node.named_descendant_for_point_range(&self, Point start_point, Point end_point)
{
	if (try Node result = self.descendant_for_point_range(start_point, end_point))
	{
		Node current = result;
		while (!current.is_named())
		{
			if (try Node parent = current.parent())
			{
				current = parent;
				continue;
			}
			break;
		}
		return current;
	}
	return NOT_FOUND~;
}

<*
 The first child of the node that stands at or behind the given byte, the
 anonymous children are left out when they are not wanted.
*>
fn Node? Node.child_for_byte(&self, uint byte, bool include_anonymous)
{
	List{Node} children;
	children.init(mem, 8);
	defer children.free();
	self.visible_children(&children);
	foreach (Node child : children.array_view())
	{
		if (!include_anonymous && !child.is_named()) continue;
		if (child.end_byte() > byte) return child;
	}
	return NOT_FOUND~;
}

<*
 The smallest named node that spans the given byte range.
*>
fn Node? Node.named_descendant_for_byte_range(&self, uint start_byte, uint end_byte)
{
	// The smallest node that spans the range, the walk goes up from there
	// until a named node is found.
	if (try Node result = self.descendant_for_byte_range(start_byte, end_byte))
	{
		Node current = result;
		while (!current.is_named())
		{
			if (try Node parent = current.parent())
			{
				current = parent;
				continue;
			}
			break;
		}
		return current;
	}
	return NOT_FOUND~;
}

<*
 The field name of a child of a node, empty when the child has no field.
*>
fn String? Node.field_name_for_child(&self, sz child_index)
{
	Node result = *self;
	bool did_descend = true;
	String? inherited = NOT_FOUND~;
	while (did_descend)
	{
		did_descend = false;
		sz seen = 0;
		ChildIterator it = result.iterator();
		while (it.next())
		{
			Node child = it.node;
			sz structural_index = it.structural_index - 1;
			if (child.is_relevant(true))
			{
				if (seen == child_index)
				{
					if (child.is_extra()) return NOT_FOUND~;
					if (try String name = field_name_at(&result.tree.language, result.subtree(), structural_index)) return name;
					return inherited;
				}
				seen++;
			}
			else
			{
				sz grandchild_index = child_index - seen;
				uint grandchild_count = child.relevant_child_count(true);
				if (grandchild_index < grandchild_count)
				{
					if (!child.is_extra())
					{
						if (try String name = field_name_at(&result.tree.language, result.subtree(), structural_index)) inherited = name;
					}
					else
					{
						inherited = NOT_FOUND~;
					}
					did_descend = true;
					result = child;
					child_index = grandchild_index;
					break;
				}
				seen += grandchild_count;
			}
		}
	}
	return NOT_FOUND~;
}

<*
 The field name that a production gives to one of its children.
*>
fn String? field_name_at(ts_language::Language* language, ts_subtree::Subtree* parent, sz structural_index)
{
	ts_abi::FieldMapEntry[] map = language.field_map(parent.production_id);
	foreach (ts_abi::FieldMapEntry entry : map)
	{
		if (!entry.inherited && (sz)entry.child_index == structural_index)
		{
			return language.field_name(entry.field_id);
		}
	}
	return NOT_FOUND~;
}

<*
 One step of the walk that writes the s expression. The walk keeps its own
 stack, a tree that is very deep does not use the stack of the machine.
*>
struct SexpStep
{
	sz index;
	ushort alias_symbol;
	ushort symbol;
	String field_name;
	bool is_visible;
	bool alias_is_named;
	bool is_missing;
	bool is_root;
	bool opened;
	ushort* alias_sequence;
	ts_abi::FieldMapEntry[] field_map;
	sz structural_index;
	sz child_position;
	sz child_count;
	sz first_child;
}

<*
 Prepare one step of the walk that writes the s expression.
*>
fn SexpStep sexp_step(ts_language::Language* language, ts_tree::Tree* tree, sz index, ushort alias_symbol, String field_name, bool is_root, bool include_all)
{
	ts_subtree::Subtree* node = tree.nodes.get_ref(index);
	SexpStep step;
	step.index = index;
	step.alias_symbol = alias_symbol;
	step.alias_is_named = alias_symbol != 0 && language.symbol_metadata(alias_symbol).named;
	step.is_missing = node.missing;
	step.symbol = alias_symbol != 0 ? alias_symbol : node.symbol;
	step.is_visible = include_all || step.is_missing || (alias_symbol != 0 ? step.alias_is_named : (node.visible && node.named));
	step.field_name = field_name;
	step.is_root = is_root;
	step.opened = false;
	step.alias_sequence = null;
	if (node.production_id != 0 && language.raw.alias_sequences != null)
	{
		ushort* sequences = language.raw.alias_sequences;
		step.alias_sequence = sequences + ((usz)node.production_id * (usz)language.max_alias_sequence_length());
	}
	step.field_map = language.field_map(node.production_id);
	step.structural_index = 0;
	step.child_position = 0;
	step.child_count = node.child_count;
	step.first_child = node.first_child;
	return step;
}

<*
 Write the tree of a node as an s expression, the same shape that the C
 runtime prints. The walk keeps its own stack, a tree that is very deep
 does not use the stack of the machine.
*>
fn void write_sexp(ts_language::Language* language, ts_tree::Tree* tree, sz index, ushort alias_symbol, String field_name, bool is_root, bool include_all, DString* out)
{
	List{SexpStep} stack;
	stack.init(mem, 32);
	defer stack.free();
	stack.push(sexp_step(language, tree, index, alias_symbol, field_name, is_root, include_all));

	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		SexpStep* step = stack.get_ref(top);
		if (!step.opened)
		{
			step.opened = true;
			if (step.is_visible)
			{
				if (!step.is_root)
				{
					out.append_string(" ");
					if (step.field_name.len > 0)
					{
						out.append_string(step.field_name);
						out.append_string(": ");
					}
				}
				if (step.is_missing)
				{
					// A token that is missing in the input shows up in the s
					// expression with the name of the token.
					out.append_string("(MISSING ");
					if (step.alias_is_named || tree.nodes.get_ref(step.index).named)
					{
						if (try String name = language.symbol_name(step.symbol)) out.append_string(name);
					}
					else
					{
						out.append_string("\"");
						if (try String name = language.symbol_name(step.symbol)) out.append_string(name);
						out.append_string("\"");
					}
				}
				else
				{
					out.append_string("(");
					if (try String name = language.symbol_name(step.symbol)) out.append_string(name);
				}
			}
			else if (step.is_root)
			{
				out.append_string("(");
				if (try String name = language.symbol_name(step.symbol)) out.append_string(name);
			}
		}
		if (step.child_position < step.child_count)
		{
			sz child_index = tree.links[step.first_child + step.child_position];
			ts_subtree::Subtree* child = tree.nodes.get_ref(child_index);
			ushort child_alias = 0;
			String child_field = "";
			if (!child.extra)
			{
				if (step.alias_sequence != null) child_alias = step.alias_sequence[step.structural_index];
				if (!step.is_visible) child_field = step.field_name;
				foreach (ts_abi::FieldMapEntry entry : step.field_map)
				{
					if (!entry.inherited && (sz)entry.child_index == step.structural_index)
					{
						if (try String name = language.field_name(entry.field_id)) child_field = name;
						break;
					}
				}
				step.structural_index++;
			}
			step.child_position++;
			stack.push(sexp_step(language, tree, child_index, child_alias, child_field, false, include_all));
			continue;
		}
		if (step.is_visible) out.append_string(")");
		stack.remove_at(top);
	}
}

<*
 The s expression of a node, the caller owns the returned string.
*>
fn DString Node.sexp(&self)
{
	DString result;
	result.init(mem);
	write_sexp(&self.tree.language, self.tree, self.index, self.alias_symbol, "", true, false, &result);
	return result;
}

<*
 The s expression of a node with every node in it, the anonymous tokens
 are part of the text as well.
*>
fn DString Node.sexp_all(&self)
{
	DString result;
	result.init(mem);
	write_sexp(&self.tree.language, self.tree, self.index, self.alias_symbol, "", true, true, &result);
	return result;
}
