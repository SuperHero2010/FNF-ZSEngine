// Fork of haxe.format.JsonParser with optional fast-skip of the "notes" array (see skipChart).
// Progress output is gated on #if sys.

/*
 * Copyright (C)2005-2019 Haxe Foundation
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
 * DEALINGS IN THE SOFTWARE.
 */

package backend;

import flixel.math.FlxMath;
import haxe.Timer;
import haxe.ds.Vector;

class SongJson
{
	static public inline function parse(str:String):Dynamic
	{
		return new SongJson(str).doParse();
	}

	var str:String;
	var pos:Int;
	var time:Float = Timer.stamp();
	public static var skipChart:Bool = false;
	public static var log:Bool = true;

	// Section deduplication cache
	var sectionCache:Map<String, Dynamic> = new Map();

	function new(str:String)
	{
		this.str = str;
		this.pos = 0;
		this.bracketMode = 0;
	}

	var prepareSkipMode:Bool = false;
	var skipMode:Bool = false;
	var skipDone:Bool = false;

	function doParse():Dynamic
	{
		var result = parseRec();
		if (log)
		{
			try {
				Sys.stdout().writeString('\x1b[0G$pos/${str.length}');
			}
			catch (_:Dynamic) {}
		}
		while (!StringTools.isEof(c = nextChar()))
		{
			switch (c)
			{
				case ' '.code, '\r'.code, '\n'.code, '\t'.code:
				default:
					invalidChar();
			}
		}
		#if sys
		if (log)
		{
			try {
				Sys.print("\n");
			}
			catch (_:Dynamic) {}
		}
		#end
		return result;
	}

	var c:Int = 0;
	var field:String = null;
	var comma:Null<Bool> = null;
	var save:Int = 0;

	var bracketMode:Int = 0;
	var b_p:Vector<Null<Int>> = new Vector<Null<Int>>(4, null);
	var b_s:Vector<Null<Int>> = new Vector<Null<Int>>(4, null);
	final skipPattern:String = "[]{}";

	var objLayer:Int = -1;
	var obj:Array<Dynamic> = [];

	var arrLayer:Int = -1;
	var arr = [];

	var returnObject:Array<Dynamic> = [];

	// Section deduplication tracking
	var inNotesArray:Bool = false;
	var currentSectionFields:Map<String, Dynamic> = new Map();
	var currentSectionKey:String = null;

	function parseRec():Dynamic
	{
		while (true)
		{
			if (obj[objLayer + 1] != null)
				obj[objLayer + 1] == null;
			if (arr[arrLayer + 1] != null)
				arr[arrLayer + 1] == null;
			c = nextChar();
			if (skipMode)
			{
				showProgress();

				var bracketCount = 0;
				var inString = false;
				var escapeNext = false;

				while (pos < str.length)
				{
					// Fast-forward to next bracket character
					var nextBracket = -1;
					var minPos = str.length;
					for (bracketChar in ['[', ']', '{', '}'])
					{
						var found = str.indexOf(bracketChar, pos);
						if (found != -1 && found < minPos)
						{
							minPos = found;
							nextBracket = bracketChar.charCodeAt(0);
						}
					}

					if (nextBracket == -1)
					{
						// No more brackets, should have found the end
						prepareSkipMode = skipMode = false;
						break;
					}

					// Count all brackets and quotes in the skipped section
					var checkPos = pos;
					var inStringSection = false;
					var escapeNextSection = false;

					while (checkPos <= minPos)
					{
						var qc = StringTools.fastCodeAt(str, checkPos);

						if (escapeNextSection)
						{
							escapeNextSection = false;
							checkPos++;
							continue;
						}

						if (qc == '\\'.code)
						{
							escapeNextSection = true;
							checkPos++;
							continue;
						}

						if (qc == '"'.code)
						{
							inStringSection = !inStringSection;
						}

						// Count brackets only if not in string
						if (!inStringSection)
						{
							if (qc == '['.code)
								bracketCount++;
							else if (qc == ']'.code)
								bracketCount--;
							else if (qc == '{'.code)
								bracketCount++;
							else if (qc == '}'.code)
								bracketCount--;
						}

						checkPos++;
					}

					// Jump to after the bracket we found
					pos = minPos + 1;

					if (bracketCount == 0)
					{
						prepareSkipMode = skipMode = false;
						comma = true;
						skipDone = true;
						break;
					}

					if (pos % 100000 == 0)
						showProgress();
				}

				if (skipDone)
					return [];
				continue;
			}

			switch (c)
			{
				case ' '.code, '\r'.code, '\n'.code, '\t'.code:
				case '{'.code:
					obj[++objLayer] = {};
					field = null;
					comma = null;
					var sectionFields:Map<String, Dynamic> = new Map();
					while (true)
					{
						showProgress();
						c = nextChar();
						switch (c)
						{
							case ' '.code, '\r'.code, '\n'.code, '\t'.code:
							case '}'.code:
								if (field != null || comma == false)
									invalidChar();
								comma = null;

								// Section deduplication: if we're in notes array and this is a section
								if (inNotesArray && skipChart)
								{
									var cacheKey = createSectionCacheKey(obj[objLayer]);
									if (cacheKey != null && sectionCache.exists(cacheKey))
									{
										obj[objLayer--] = sectionCache.get(cacheKey);
										return obj[objLayer + 1];
									}
									else if (cacheKey != null)
									{
										sectionCache.set(cacheKey, obj[objLayer]);
									}
								}

								return obj[objLayer--];
							case ':'.code:
								if (field == null)
									invalidChar();
								var value = parseRec();
								Reflect.setField(obj[objLayer], field, value);
								if (inNotesArray && field != "sectionNotes")
								{
									sectionFields.set(field, value);
								}
								field = null;
								comma = true;
							case ','.code:
								if (comma)
									comma = false
								else
									invalidChar();
							case '"'.code:
								if (field != null || comma)
									invalidChar();
								field = parseString();
								if (skipChart && field == "notes")
									prepareSkipMode = true;
							default:
								invalidChar();
						}
					}
				case '['.code:
					if (prepareSkipMode)
					{
						var chrode:Int = 0;

						do
						{
							chrode = nextChar();
							if (chrode == ']'.code)
							{
								if (comma == false)
									invalidChar();
								comma = null;
								prepareSkipMode = false;
								return [];
							}
						}
						while (chrode == ' '.code || chrode == '\r'.code || chrode == '\n'.code || chrode == '\t'.code);

						skipMode = true;
						inNotesArray = true;
						continue;
					}
					arr[++arrLayer] = [];
					comma = null;
					while (true)
					{
						showProgress();
						c = nextChar();
						switch (c)
						{
							case ' '.code, '\r'.code, '\n'.code, '\t'.code:
							case ']'.code:
								if (comma == false)
									invalidChar();
								comma = null;
								inNotesArray = false;
								return arr[arrLayer--];
							case ','.code:
								if (comma)
									comma = false
								else
									invalidChar();
							default:
								if (comma)
									invalidChar();
								pos--;
								arr[arrLayer].push(parseRec());
								comma = true;
						}
					}
				case 't'.code:
					save = pos;
					if (nextChar() != 'r'.code || nextChar() != 'u'.code || nextChar() != 'e'.code)
					{
						pos = save;
						invalidChar();
					}
					return true;
				case 'f'.code:
					save = pos;
					if (nextChar() != 'a'.code || nextChar() != 'l'.code || nextChar() != 's'.code || nextChar() != 'e'.code)
					{
						pos = save;
						invalidChar();
					}
					return false;
				case 'n'.code:
					save = pos;
					if (nextChar() != 'u'.code || nextChar() != 'l'.code || nextChar() != 'l'.code)
					{
						pos = save;
						invalidChar();
					}
					return null;
				case '"'.code:
					return parseString();
				case '0'.code, '1'.code, '2'.code, '3'.code, '4'.code, '5'.code, '6'.code, '7'.code, '8'.code, '9'.code,
					'-'.code:
					return parseNumber(c);
				default:
					if (StringTools.isEof(c))
						return returnObject;
					invalidChar();
			}
		}
	}

	function showProgress()
	{
		if (Timer.stamp() - time > 0.1)
		{
			if (Main.isConsoleAvailable && log)
			{
				try {
					Sys.stdout().writeString('\x1b[0G$pos/${str.length}');
					Sys.stdout().flush();
				}
				catch (_:Dynamic) {}
			}
			time = Timer.stamp();
		}
	}

	var start:Int;
	var buf:StringBuf = null;
	var prev:Int;
	var uc:Int;

	function parseString()
	{
		start = pos;
		buf = null;
		#if target.unicode
		prev = -1;
		inline function cancelSurrogate()
		{
			buf.addChar(0xFFFD);
			prev = -1;
		}
		#end
		while (true)
		{
			c = nextChar();
			if (c == '"'.code)
				break;
			if (c == '\\'.code)
			{
				if (buf == null)
					buf = new StringBuf();
				buf.addSub(str, start, pos - start - 1);
				c = nextChar();
				#if target.unicode
				if (c != "u".code && prev != -1)
					cancelSurrogate();
				#end
				switch (c)
				{
					case "r".code:
						buf.addChar("\r".code);
					case "n".code:
						buf.addChar("\n".code);
					case "t".code:
						buf.addChar("\t".code);
					case "b".code:
						buf.addChar(8);
					case "f".code:
						buf.addChar(12);
					case "/".code, '\\'.code, '"'.code:
						buf.addChar(c);
					case 'u'.code:
						uc = Std.parseInt("0x" + str.substr(pos, 4));
						pos += 4;
						#if !target.unicode
						if (uc <= 0x7F)
							buf.addChar(uc);
						else if (uc <= 0x7FF)
						{
							buf.addChar(0xC0 | (uc >> 6));
							buf.addChar(0x80 | (uc & 63));
						}
						else if (uc <= 0xFFFF)
						{
							buf.addChar(0xE0 | (uc >> 12));
							buf.addChar(0x80 | ((uc >> 6) & 63));
							buf.addChar(0x80 | (uc & 63));
						}
						else
						{
							buf.addChar(0xF0 | (uc >> 18));
							buf.addChar(0x80 | ((uc >> 12) & 63));
							buf.addChar(0x80 | ((uc >> 6) & 63));
							buf.addChar(0x80 | (uc & 63));
						}
						#else
						if (prev != -1)
						{
							if (uc < 0xDC00 || uc > 0xDFFF)
								cancelSurrogate();
							else
							{
								buf.addChar(((prev - 0xD800) << 10) + (uc - 0xDC00) + 0x10000);
								prev = -1;
							}
						}
						else if (uc >= 0xD800 && uc <= 0xDBFF)
							prev = uc;
						else
							buf.addChar(uc);
						#end
					default:
						throw "Invalid escape sequence \\" + String.fromCharCode(c) + " at position " + (pos - 1);
				}
				start = pos;
			}
			#if !(target.unicode)
			else if (c >= 0x80)
			{
				pos++;
				if (c >= 0xFC)
					pos += 4;
				else if (c >= 0xF8)
					pos += 3;
				else if (c >= 0xF0)
					pos += 2;
				else if (c >= 0xE0)
					pos++;
			}
			#end
			else if (StringTools.isEof(c))
				throw "Unclosed string";
		}
		#if target.unicode
		if (prev != -1)
			cancelSurrogate();
		#end
		if (buf == null)
			return str.substr(start, pos - start - 1);
		buf.addSub(str, start, pos - start - 1);
		return buf.toString();
	}

	var minus:Bool;
	var digit:Bool;
	var zero:Bool;
	var point:Bool = false;
	var e:Bool = false;
	var pm:Bool = false;
	var end:Bool = false;
	var f:Float;
	var i:Int;

	inline function parseNumber(c:Int):Dynamic
	{
		start = pos - 1;
		minus = c == '-'.code;
		digit = !minus;
		zero = c == '0'.code;
		point = e = pm = end = false;
		while (true)
		{
			switch (c = nextChar())
			{
				case '0'.code:
					if (zero && !point)
						invalidNumber(start);
					if (minus)
					{
						minus = false;
						zero = true;
					}
					digit = true;
				case '1'.code, '2'.code, '3'.code, '4'.code, '5'.code, '6'.code, '7'.code, '8'.code, '9'.code:
					if (zero && !point)
						invalidNumber(start);
					if (minus)
						minus = false;
					digit = true;
					zero = false;
				case '.'.code:
					if (minus || point || e)
						invalidNumber(start);
					digit = false;
					point = true;
				case 'e'.code, 'E'.code:
					if (minus || zero || e)
						invalidNumber(start);
					digit = false;
					e = true;
				case '+'.code, '-'.code:
					if (!e || pm)
						invalidNumber(start);
					digit = false;
					pm = true;
				default:
					if (!digit)
						invalidNumber(start);
					pos--;
					end = true;
			}
			if (end)
				break;
		}

		f = Std.parseFloat(str.substr(start, pos - start));
		if (point)
			return f;
		i = Std.int(f);
		return if (i == f) i else f;
	}

	inline function nextChar()
		return StringTools.fastCodeAt(str, pos++);

	function invalidChar()
	{
		pos--;
		throw "Invalid char " + StringTools.fastCodeAt(str, pos) + " at position " + pos;
	}

	function invalidNumber(start:Int)
		throw "Invalid number at position " + start + ": " + str.substr(start, pos - start);

	// Create a cache key from section object (excluding sectionNotes)
	function createSectionCacheKey(section:Dynamic):String
	{
		if (section == null) return null;

		var keyParts:Array<String> = [];
		var fields = Reflect.fields(section);

		for (field in fields)
		{
			if (field == "sectionNotes") continue;

			var value = Reflect.field(section, field);
			var valueStr = switch (Type.typeof(value))
			{
				case TInt: Std.string(value);
				case TFloat: Std.string(value);
				case TClass(String): value;
				case TBool: Std.string(value);
				default: "";
			}
			if (valueStr != "")
			{
				keyParts.push('$field:$valueStr');
			}
		}

		if (keyParts.length == 0) return null;
		keyParts.sort(function(a, b) return Reflect.compare(a, b));
		return keyParts.join("|");
	}
}