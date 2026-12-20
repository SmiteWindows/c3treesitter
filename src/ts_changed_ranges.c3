<*
 Module ts_changed_ranges:

 The ranges of the text that two trees do not agree on. The old tree has
 to be told about the change with Tree.edit before it is used, the ranges
 that come back are in the coordinates of the new text.

 The walk compares the two trees side by side. A pair of nodes that looks
 the same is left alone, a pair that does not is broken up into its
 children until the leaves are reached. The children are lined up by the
 symbol and the place they stand at, a child that is only in one of the
 two trees is a change on its own.
*>
module ts_changed_ranges;
import std::collections::list;
import std::core::mem;
import ts_lexer;
import ts_node;
import ts_subtree;
import ts_tree;

<*
 One range of the text that the two trees do not agree on.
*>
struct Range
{
	uint start_byte;
	uint end_byte;
	Point start_point;
	Point end_point;
}

<*
 One pair of nodes that the walk compares.
*>
struct Task
{
	sz old_index;
	sz new_index;
}

<*
 The number of children that the walk looks at when it tries to line up
 the children of two nodes that do not match.
*>
const usz RESYNC_WINDOW = 32;

<*
 Put a range into the list, a range that touches the one before it grows
 it. A range that covers no text is left out.
*>
fn void add_range(List{Range}* ranges, uint start_byte, uint end_byte, Point start_point, Point end_point)
{
	if (end_byte <= start_byte) return;
	if (ranges.len())
	{
		Range* last = ranges.get_ref((sz)ranges.len() - 1);
		if (start_byte <= last.end_byte)
		{
			if (end_byte > last.end_byte)
			{
				last.end_byte = end_byte;
				last.end_point = end_point;
			}
			return;
		}
	}
	Range range;
	range.start_byte = start_byte;
	range.end_byte = end_byte;
	range.start_point = start_point;
	range.end_point = end_point;
	ranges.push(range);
}

<*
 Put the range of a node into the list.
*>
fn void add_node_range(List{Range}* ranges, ts_node::Node node)
{
	add_range(ranges, node.start_byte(), node.end_byte(), node.start_point(), node.end_point());
}

<*
 True when the two nodes look the same, the text below them did not
 change.
*>
fn bool nodes_look_the_same(ts_subtree::Subtree* old_node, ts_subtree::Subtree* new_node)
{
	if (old_node.symbol != new_node.symbol) return false;
	if (old_node.start_byte != new_node.start_byte) return false;
	if (old_node.end_byte != new_node.end_byte) return false;
	if (old_node.visible_child_count != new_node.visible_child_count) return false;
	// A node that the change touched may hold a different text even when
	// it looks the same.
	if (old_node.has_changes) return false;
	return true;
}

<*
 The ranges of the text that the two trees do not agree on. The caller
 owns the list and releases it with free.
*>
fn List{Range} changed_ranges(ts_tree::Tree* old_tree, ts_tree::Tree* new_tree)
{
	List{Range} result;
	result.init(mem, 8);
	if (!old_tree || !new_tree) return result;
	if (old_tree.root == ts_subtree::NO_NODE) return result;
	if (new_tree.root == ts_subtree::NO_NODE) return result;

	List{ts_node::Node} old_children;
	old_children.init(mem, 8);
	defer old_children.free();
	List{ts_node::Node} new_children;
	new_children.init(mem, 8);
	defer new_children.free();
	List{Task} stack;
	stack.init(mem, 32);
	defer stack.free();

	stack.push((Task){ .old_index = old_tree.root, .new_index = new_tree.root });

	while (stack.len())
	{
		sz top = (sz)stack.len() - 1;
		Task task = stack.get_ref(top)[0];
		stack.remove_at(top);

		ts_subtree::Subtree* old_node = old_tree.nodes.get_ref(task.old_index);
		ts_subtree::Subtree* new_node = new_tree.nodes.get_ref(task.new_index);

		if (nodes_look_the_same(old_node, new_node)) continue;

		ts_node::Node old_handle = (ts_node::Node){ .tree = old_tree, .index = task.old_index, .alias_symbol = 0 };
		ts_node::Node new_handle = (ts_node::Node){ .tree = new_tree, .index = task.new_index, .alias_symbol = 0 };
		old_children.clear();
		new_children.clear();
		old_handle.visible_children(&old_children);
		new_handle.visible_children(&new_children);

		if (!old_children.len() && !new_children.len())
		{
			// Two leaves that do not agree, the text between them changed.
			uint start_byte = old_node.start_byte < new_node.start_byte ? old_node.start_byte : new_node.start_byte;
			uint end_byte = old_node.end_byte > new_node.end_byte ? old_node.end_byte : new_node.end_byte;
			Point start_point = old_node.start_byte <= new_node.start_byte ? old_node.start_point : new_node.start_point;
			Point end_point = old_node.end_byte >= new_node.end_byte ? old_node.end_point : new_node.end_point;
			add_range(&result, start_byte, end_byte, start_point, end_point);
			continue;
		}

		// The children of the two nodes are lined up. A child that stands
		// at the same place with the same symbol belongs to both of them.
		usz i = 0;
		usz j = 0;
		usz old_count = (usz)old_children.len();
		usz new_count = (usz)new_children.len();
		while (i < old_count || j < new_count)
		{
			if (i < old_count && j < new_count)
			{
				ts_node::Node old_child = old_children.get_ref((sz)i)[0];
				ts_node::Node new_child = new_children.get_ref((sz)j)[0];
				if (old_child.symbol() == new_child.symbol() && old_child.start_byte() == new_child.start_byte())
				{
					stack.push((Task){ .old_index = old_child.index, .new_index = new_child.index });
					i++;
					j++;
					continue;
				}

				// The children do not line up. The old child may still be
				// found further down in the new tree, the new children in
				// between were inserted.
				bool found = false;
				usz found_index = 0;
				usz limit = j + RESYNC_WINDOW;
				if (limit > new_count) limit = new_count;
				for (usz k = j + 1; k < limit; k++)
				{
					ts_node::Node candidate = new_children.get_ref((sz)k)[0];
					if (candidate.symbol() == old_child.symbol() && candidate.start_byte() == old_child.start_byte())
					{
						found = true;
						found_index = k;
						break;
					}
				}
				if (found)
				{
					for (usz k = j; k < found_index; k++) add_node_range(&result, new_children.get_ref((sz)k)[0]);
					j = found_index;
					continue;
				}

				// The old child is gone.
				add_node_range(&result, old_child);
				i++;
				continue;
			}
			if (i < old_count)
			{
				add_node_range(&result, old_children.get_ref((sz)i)[0]);
				i++;
				continue;
			}
			add_node_range(&result, new_children.get_ref((sz)j)[0]);
			j++;
		}
	}
	return result;
}
