<*
 Module ts_cursor:

 A cursor walks a syntax tree without building a list of nodes. The cursor
 keeps the path that it took from the root of the tree so that it can go
 back up again.
*>
module ts_cursor;
import std::collections::list;
import std::core::mem;
import std::core::string;
import ts_node;
import ts_tree;

<*
 A cursor over a syntax tree.
*>
struct Cursor
{
	ts_tree::Tree* tree;
	ts_node::Node node;
	List{ts_node::Node} ancestors;
}

<*
 Prepare a cursor at the root of a tree.
*>
fn void Cursor.init(&self, ts_tree::Tree* tree)
{
	self.tree = tree;
	self.node = ts_node::tree_root_node(tree);
	self.ancestors.init(mem, 16);
}

<*
 Release a cursor.
*>
fn void Cursor.release(&self)
{
	self.ancestors.free();
}

fn ts_node::Node Cursor.current_node(&self) => self.node;

<*
 The name of the field that the current node sits in.
*>
fn String? Cursor.current_field_name(&self)
{
	if (!self.ancestors.len()) return NOT_FOUND~;
	ts_node::Node parent = self.ancestors[self.ancestors.len() - 1];
	return parent.field_name_for_child(self.index_in_parent());
}

<*
 The index of the current node in the child list of its parent.
*>
fn sz Cursor.index_in_parent(&self)
{
	if (!self.ancestors.len()) return 0;
	ts_node::Node parent = self.ancestors[self.ancestors.len() - 1];
	sz index = 0;
	ts_node::ChildIterator it = parent.iterator();
	while (it.next())
	{
		ts_node::Node child = it.node;
		if (child.is_relevant(true))
		{
			if (child.index == self.node.index) return index;
			index++;
		}
		else
		{
			index += child.relevant_child_count(true);
		}
	}
	return 0;
}

<*
 Remember the current node so that the cursor can go back to it.
*>
fn void Cursor.push_ancestor(&self)
{
	self.ancestors.push(self.node);
}

<*
 Move the cursor to the first child of the current node.
*>
fn bool Cursor.goto_first_child(&self)
{
	if (try ts_node::Node child = self.node.child(0))
	{
		self.push_ancestor();
		self.node = child;
		return true;
	}
	return false;
}

<*
 Move the cursor to the next sibling of the current node.
*>
fn bool Cursor.goto_next_sibling(&self)
{
	if (try ts_node::Node sibling = self.node.next_sibling())
	{
		self.node = sibling;
		return true;
	}
	return false;
}

<*
 Move the cursor to the parent of the current node.
*>
fn bool Cursor.goto_parent(&self)
{
	if (!self.ancestors.len()) return false;
	self.node = self.ancestors[self.ancestors.len() - 1];
	self.ancestors.remove_at(self.ancestors.len() - 1);
	return true;
}

<*
 Move the cursor to the first child that starts at or after the given
 byte offset.
*>
fn bool Cursor.goto_first_child_for_byte(&self, uint byte)
{
	sz count = self.node.child_count();
	for (sz i = 0; i < count; i++)
	{
		if (try ts_node::Node child = self.node.child(i))
		{
			if (child.end_byte() > byte)
			{
				self.push_ancestor();
				self.node = child;
				return true;
			}
		}
	}
	return false;
}
