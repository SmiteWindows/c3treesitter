<*
 Module file_text:

 A helper that reads a file into a list of bytes. The list owns the text
 and it has to live as long as the text is used.
*>
module file_text;

import std::collections::list;
import std::core::mem;
import std::core::string;
import std::io;
import std::io::file;

<*
 Read a file into a list of bytes, the list keeps the text.
*>
fn bool read_file(String path, List{char}* buffer)
{
	if (try io::File handle = file::open(path, "rb"))
	{
		defer handle.close();
		char[4096] chunk;
		while (true)
		{
			if (try sz read = handle.read(chunk[0..4095]))
			{
				if (!read) break;
				for (sz i = 0; i < read; i++) buffer.push(chunk[i]);
			}
			else
			{
				break;
			}
		}
		return true;
	}
	return false;
}
