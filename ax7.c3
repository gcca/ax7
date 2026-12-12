import libc;
import std::collections;
import std::io;

fn int main(String[] args)
{
	if (args.len != 2)
	{
		usage();
		return libc::EXIT_FAILURE;
	}

	char[]? text = file::load_temp(args[1]);
	if (catch err = text)
	{
		io::eprintfn("Cannot read '%s': %s", args[1], err);
		return libc::EXIT_FAILURE;
	}

	Lexer lexer = { .text = text, .carr = text.ptr };
	lexer.readAll();
	foreach (token : lexer.tokens) token.print();

	Parser parser = { .ast = null, .lexer = &lexer };
	parser.parseAll();

	return libc::EXIT_SUCCESS;
}

fn void usage()
{
	io::eprintn("Usage: ax7 <file.ax7>");
}

struct Lexer
{
	char[] text;
	char* carr;
	List{Token} tokens;
}

fn void Lexer.readAll(&self)
{
	char* it  = self.text.ptr;
	char* eob = it + self.text.len;

	while (it < eob)
	{
		while (it < eob && (*it == ' ' || *it == '\n')) ++it;
		if (it >= eob) break;

		char* start = it;
		char* end   = eob;

		Lookahead lookahead = Lookahead.SYM;

		while (1)
		{
			switch (*it)
			{
				case '.':
				case ',':
				case '(':
				case ')':
				case '{':
				case '}':
				case '>':
				case '<':
					if (it == start)
					{
						lookahead = (Lookahead)*it;
						++it;
					}
					else if (*it == '(') // TODO: avoid re-eval
					{
						lookahead = Lookahead.CALL;
					}
					end = it;
				case '+':
					if (*(it + 1) == '=')
					{
						lookahead = Lookahead.ADD_ASS;
						++it;
					}
					else if (*(it + 1) == '+')
					{
						lookahead = Lookahead.INC;
						++it;
					}
					else
					{
						lookahead = (Lookahead)*it;
					}
					end = ++it;
				case '-':
					if (*(it + 1) == '=')
					{
						lookahead = Lookahead.SUB_ASS;
						++it;
					}
					else if (*(it + 1) == '-')
					{
						lookahead = Lookahead.DEC;
						++it;
					}
					else
					{
						lookahead = (Lookahead)*it;
					}
					end = ++it;
				case '*':
					if (*(it + 1) == '=')
					{
						lookahead = Lookahead.MUL_ASS;
						++it;
					}
					else
					{
						lookahead = (Lookahead)*it;
					}
					end = ++it;
				case '/':
					if (*(it + 1) == '=')
					{
						lookahead = Lookahead.DIV_ASS;
						++it;
					}
					else
					{
						lookahead = (Lookahead)*it;
					}
					end = ++it;
				case '=':
					if (*(it + 1) == '=')
					{
						lookahead = Lookahead.EQ;
						++it;
					}
					else if (*(it + 1) == '>')
					{
						lookahead = Lookahead.RARW;
						++it;
					}
					else
					{
						lookahead = (Lookahead)*it;
					}
					end = ++it;
				case '"':
					lookahead = Lookahead.STR;
					while (++it < eob && *it != '"');++start;
					end = it;
					if (it < eob) ++it;
				case ':':
					if (*(it + 1) != ':') continue;
					lookahead = Lookahead.DEF;
					it += 2;
					end = it;
				case '0'..'9':
					while (++it < eob && (isdigit(*it) || *it == '.'));lookahead = Lookahead.NUM;
					end = it;
				case ' ':
				case '\n':
					end = it++;
				default:
					while (*++it && isidentifier(*it));end = it;
					lookahead = *it == '(' ? Lookahead.CALL : evalReserved(start, end, Lookahead.ID);
			}
			break;
		}

		self.tokens.push(
			{
				.start = start,
				.end = end,
				.lookahead = lookahead,
				.print_fn = &tokenPrintSym,
			}
		);

		if (*end == '\n')
		{
			self.tokens.push(
				{
					.start = end,
					.end = end + 1,
					.lookahead = Lookahead.EOG,
					.print_fn = &tokenPrintSym,
				}
			);
			*end = ' ';
			++it;
		}
	}
}

macro bool isdigit(char c) => c >= '0' && c <= '9';
macro bool islower(char c) => c >= 'a' && c <= 'z';
macro bool isupper(char c) => c >= 'A' && c <= 'Z';
macro bool isidentifier(char c) => islower(c) || isupper(c) || isdigit(c) || c == '_' || c == '$';

constset Lookahead : int
{
	SYM = 256,
	NUM,
	STR,

	LE,
	GE,
	EQ,
	NE,

	INC,
	DEC,

	ADD_ASS,
	SUB_ASS,
	MUL_ASS,
	DIV_ASS,

	ID,
	CALL,
	DEF,
	RARW,
	EOG,

	IF,
	ELSE,
	WHILE,
	BREAK,
	CONTINUE,
}

macro Lookahead evalReserved(char* start, char* end, Lookahead fallback)
{
	sz len = end - start;
	switch (len)
	{
		case 2:
			if (start[0] == 'i' && start[1] == 'f') return IF;
		case 4:
			if ((String)start[:4] == "else") return ELSE;
		case 5:
			switch (start[0])
			{
				case 'w': if ((String)start[1:4] == "hile") return WHILE;
				case 'b': if ((String)start[1:4] == "reak") return BREAK;
			}
		case 8:
			if ((String)start[:8] == "continue") return CONTINUE;
	}
	return fallback;
}

alias TokenPrint = fn void(Token*, OutStream);

struct Token
{
	char* start, end;
	Lookahead lookahead;
	TokenPrint print_fn;
}

fn void Token.print(&self, OutStream out = io::stdout()) => self.print_fn(self, out);

fn void tokenPrintSym(Token* self, OutStream out)
{
	String value = (String)self.start[:self.end - self.start];
	if (self.lookahead < Lookahead.SYM)
	{
		io::fprintfn(out, "%9c  %s", (char)self.lookahead, value);
	}
	else
	{
		io::fprintfn(out, "%9.9s  %s", Lookahead::names[(int)self.lookahead - (int)Lookahead.SYM], value);
	}
}

enum AstType
{
	PROGN,
	EXP_ASS,
}

struct Ast
{
	AstType type;
	Ast* parent;
	Ast* next;
}

struct Parser
{
	Ast* ast;
	Lexer* lexer;
}

fn void Parser.parseAll(&self)
{
	self.ast = mem::tnew(Ast, { .type = AstType.PROGN });

	Token*[512] tokens;
	usz tokens_i = 0;

	Lookahead la_exp    = Lookahead.SYM;
	Lookahead la_target = Lookahead.SYM;

	foreach (&token : self.lexer.tokens)
	{
		tokens[tokens_i++] = token;

		if (token.lookahead == (Lookahead)'=')
		{
			la_exp = (Lookahead)'=';
			la_target = Lookahead.EOG;
		}

		if (la_target == token.lookahead)
		{
		}

		if (la_target == Lookahead.SYM) continue;
	}
}

fn Ast* parseAssign(Token*[] tokens)
{
	return null;
}


fn void checkTokens(char[] input, sz count, String expected)
{
	if (input.len > 0 && input[0] == '\n') input = input[1..];
	if (expected.len > 0 && expected[0] == '\n') expected = expected[1..];

	expected = expected.treplace("      EOG\n", "      EOG   \n");

	Lexer lexer = { .text = input[:input.len - 1], .carr = input.ptr };
	defer lexer.tokens.free();
	lexer.readAll();
	test::eq(count, lexer.tokens.len());

	ByteWriter output;
	output.tinit();
	foreach (token : lexer.tokens)
	{
		token.print(&output);
	}
	test::eq(expected, output.str_view());
}

fn void test_assignment() @test
{
	char[*] input = "acc = 2026\0";
	checkTokens(input[..], 3, `
       ID  acc
        =  =
      NUM  2026
`);
}

fn void test_add() @test
{
	char[*] input = "add :: (x, y) => x + y.\0";
	checkTokens(
		input[..],
		12,
		`
       ID  add
      DEF  ::
        (  (
       ID  x
        ,  ,
       ID  y
        )  )
     RARW  =>
       ID  x
        +  +
       ID  y
        .  .
`
	);
}

fn void test_div() @test
{
	char[*] input = `
div :: (x, y) {
    if y == 0
        fail.

    x / y.
}
` "\0";
	checkTokens(
		input[..],
		24,
		`
       ID  div
      DEF  ::
        (  (
       ID  x
        ,  ,
       ID  y
        )  )
        {  {
      EOG
       IF  if
       ID  y
       EQ  ==
      NUM  0
      EOG
       ID  fail
        .  .
      EOG
       ID  x
        /  /
       ID  y
        .  .
      EOG
        }  }
      EOG
`
	);
}

fn void test_twice() @test
{
	char[*] input = `
twice :: (x) => 2.0 * x.
` "\0";
	checkTokens(
		input[..],
		11,
		`
       ID  twice
      DEF  ::
        (  (
       ID  x
        )  )
     RARW  =>
      NUM  2.0
        *  *
       ID  x
        .  .
      EOG
`
	);
}

fn void test_main_block() @test
{
	char[*] input = `
main :: {
}
` "\0";
	checkTokens(input[..], 6, `
       ID  main
      DEF  ::
        {  {
      EOG
        }  }
      EOG
`);
}

fn void test_arithmetic_assignments() @test
{
	char[*] input = `
    acc = acc + 1
    acc = acc - 1
    acc = acc * 1
    acc = acc / 1
` "\0";
	checkTokens(
		input[..],
		24,
		`
       ID  acc
        =  =
       ID  acc
        +  +
      NUM  1
      EOG
       ID  acc
        =  =
       ID  acc
        -  -
      NUM  1
      EOG
       ID  acc
        =  =
       ID  acc
        *  *
      NUM  1
      EOG
       ID  acc
        =  =
       ID  acc
        /  /
      NUM  1
      EOG
`
	);
}

fn void test_compound_assignments() @test
{
	char[*] input = `
    acc += 1
    acc -= 1
    acc *= 1
    acc /= 1
` "\0";
	checkTokens(
		input[..],
		16,
		`
       ID  acc
  ADD_ASS  +=
      NUM  1
      EOG
       ID  acc
  SUB_ASS  -=
      NUM  1
      EOG
       ID  acc
  MUL_ASS  *=
      NUM  1
      EOG
       ID  acc
  DIV_ASS  /=
      NUM  1
      EOG
`
	);
}

fn void test_inc_and_dec() @test
{
	char[*] input = `
    acc++
    acc--
    ++acc
    --acc
` "\0";
	checkTokens(
		input[..],
		12,
		`
       ID  acc
      INC  ++
      EOG
       ID  acc
      DEC  --
      EOG
      INC  ++
       ID  acc
      EOG
      DEC  --
       ID  acc
      EOG
`
	);
}

fn void test_if_else() @test
{
	char[*] input = `
    if acc > 2029 {
        print("Inf: %d", acc)
    } else {
        print("Sup: %d", acc)
    }
`
		"\0";
	checkTokens(
		input[..],
		26,
		`
       IF  if
       ID  acc
        >  >
      NUM  2029
        {  {
      EOG
     CALL  print
        (  (
      STR  Inf: %d
        ,  ,
       ID  acc
        )  )
      EOG
        }  }
     ELSE  else
        {  {
      EOG
     CALL  print
        (  (
      STR  Sup: %d
        ,  ,
       ID  acc
        )  )
      EOG
        }  }
      EOG
`
	);
}

fn void test_main_call() @test
{
	char[*] input = `
main()
` "\0";
	checkTokens(input[..], 4, `
     CALL  main
        (  (
        )  )
      EOG
`);
}
