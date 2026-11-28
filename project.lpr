program SpellbookTUI;

{$Mode ObjFPC}
{$H+}{$J-}

uses
  SysUtils, Classes, Math, Windows, StrUtils;

type
  { Got the idea from C#'s ConsoleColor }
  TConsoleColour = (
    Black,
    DarkBlue,
    DarkGreen,
    DarkCyan,
    DarkRed,
    DarkMagenta,
    DarkYellow,
    Gray,
    DarkGray,
    Blue,
    Green,
    Cyan,
    Red,
    Magenta,
    Yellow,
    White
  );

const
  AppName = 'SpellbookTUI';
  AppVersion = '0.2';
  WordListFile = 'count_1w.txt';
  MinBufferWidth = 80;

  LightGrey = Gray;
  DarkGrey = DarkGray;
  AccentColour = Green;
  ErrorColour = Red;
  RegularColour = LightGrey;
  BoldColour = White;

  MinWordLength = 3;
  SearchLimit = 100;
  MaxItemsPerRow = 4;
  ColumnGap = 2;

  AsciiArt: TStringArray = (
    '  +     +   ',
    '  ___  ___ +',
    ' |   ||   | ',
    '+|spe||bo | ',
    ' | ll|| ok| ',
    ' |   ||   | ',
    ' |-==||==-| '
  );

type
  TSearchMode = (
    SearchModeStartsWith,
    SearchModeEndsWith,
    SearchModeContains
  );

{ Global app state }

var
  hOut: handle;
  DefaultAttr: word = $07;
  searchMode: TSearchMode;
  wordlist: TStringList;

procedure Cls;
var
  info: TCONSOLESCREENBUFFERINFO;
  origin: TCOORD;
  cells, written: longword;
begin
  flush(output);

  if not GetConsoleScreenBufferInfo(hOut, info) then exit;

  origin.x := 0;
  origin.y := 0;

  FillConsoleOutputCharacter(hOut, ' ', cells, origin, written);
  FillConsoleOutputAttribute(hOut, info.wAttributes, cells, origin, written);
  SetConsoleCursorPosition(hOut, origin);
end;

function GetAttr: word;
var
  info: TCONSOLESCREENBUFFERINFO;
begin
  if GetConsoleScreenBufferInfo(hOut, info) then
    GetAttr := info.wAttributes
  else
    GetAttr := DefaultAttr;
end;

procedure SetAttr(value: word);
begin
  flush(output);
  SetConsoleTextAttribute(hOut, value);
end;

procedure ForegroundColour(value: TConsoleColour);
begin
  SetAttr(word((GetAttr and $FFF0) or ord(value)))
end;

procedure BackgroundColor(value: TConsoleColour);
begin
  SetAttr(word((GetAttr and $FF0F) or (ord(value) shl 4)))
end;

procedure ResetColour;
begin
  SetAttr(DefaultAttr)
end;

function BufferWidth: longint;
var
  info: TCONSOLESCREENBUFFERINFO;
begin
  if GetConsoleScreenBufferInfo(hOut, info) then
    BufferWidth := info.dwSize.x
  else
    raise Exception.Create(
      'Couldn''t query console buffer info: Error code '
      + IntToStr(GetLastError));
end;


function ExeRelative(const filename: string): string;
begin
  ExeRelative := ConcatPaths([ExtractFilePath(ParamStr(0)), filename])
end;

procedure LoadWordList;
var
  fullPath: string;
  lines: TStringList;
  line: string;
  pair: TStringArray;
begin
  {
    User-facing path: use the plain WordListFile const
    Internal use: fullPath
  }
  fullPath := ExeRelative(WordListFile);

  ForegroundColour(RegularColour);
  writeln(format('Loading word list %s...', [WordListFile]));

  if not FileExists(fullPath) then begin
    MessageBox(
      0,
      PChar(Format(
        'Couldn''t find %s. It must be in the same folder as the programme', [
          WordListFile
        ])),
      'Error',
      MB_OK or MB_ICONERROR);

    Halt(1)
  end;

  lines := TStringList.create;
  lines.LoadFromFile(fullPath);

  for line in lines do begin
    pair := line.Split(#9);

    if (length(pair[0]) < 3)
      or (StrToInt64(pair[1]) < 1000000) then continue;

    wordlist.Add(pair[0]);
  end;

  lines.Free
end;


function GetSearchModeName(const which: TSearchMode): string;
begin
  case which of
    SearchModeStartsWith:
      GetSearchModeName :=
        'starts with';
    SearchModeEndsWith:
      GetSearchModeName :=
        'ends with';
    SearchModeContains:
      GetSearchModeName :=
        'contains';
  end;
end;

procedure SetSearchMode(const value: TSearchMode);
begin
  searchMode := value;

  ForegroundColour(RegularColour);
  Write('Search mode has been changed to: ');

  ForegroundColour(AccentColour);
  Write(GetSearchModeName(value));

  WriteLn
end;

function FormatThousands(const value: longint): string;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.ThousandSeparator := ',';
  FormatThousands := FormatFloat('#,##0', value, fs);
end;

procedure PrintHelpPage;
begin
  ForegroundColour(RegularColour);

  WriteLn(
    'Any input without a dot prefix triggers a search' + LineEnding +
    LineEnding +
    '.help      list all the available commands' + LineEnding +
    '.clear     clear the screen' + LineEnding +
    '.status    display the current search settings' + LineEnding +
    LineEnding +
    '.starts    search by prefix' + LineEnding +
    '.contains  search by substring' + LineEnding +
    '.ends      search by suffix' + LineEnding +
    LineEnding +
    '.exit      exit this programme');
end;

procedure PrintSearchSettings;
begin
  ForegroundColour(AccentColour);
  Write(UpperCase(GetSearchModeName(searchMode)));

  ForegroundColour(RegularColour);
  Write(
    format('  |  Length: %d+  |  Limit: %d', [
      MinWordLength, SearchLimit
    ]));

  WriteLn
end;

procedure MainLoop;
var
  filtered: TStringList;
  prompt, s: string;
  a, limit: longint;
  done: boolean;
  startHighlight, endHighlight: longint;
  longest, columnWidth, columnCount: longint;
begin
  filtered := TStringList.create;
  done := false;

  repeat
    ForegroundColour(AccentColour);
    Write('spellbook> ');
    Flush(stdout);

    ForegroundColour(BoldColour);
    ReadLn(prompt);

    prompt := LowerCase(Trim(prompt));

    if prompt.IsEmpty then continue;

    if prompt.StartsWith('.') then begin
      if prompt = '.exit' then
        done := true
      else if prompt = '.clear' then begin
        Cls;
        continue
      end else if prompt = '.help' then
        PrintHelpPage

      else if prompt = '.starts' then
        SetSearchMode(SearchModeStartsWith)
      else if prompt = '.ends' then
        SetSearchMode(SearchModeEndsWith)
      else if prompt = '.contains' then
        SetSearchMode(SearchModeContains)
      else if prompt = '.status' then
        PrintSearchSettings

      else begin
        ForegroundColour(ErrorColour);
        WriteLn('Unknown command: ' + prompt);
      end;
    end else begin
      filtered.Clear;

      case searchMode of
        SearchModeStartsWith:
          for s in wordlist do
            if s.StartsWith(prompt) then
              filtered.add(s);
        SearchModeEndsWith:
          for s in wordlist do
            if s.EndsWith(prompt) then
              filtered.add(s);
        SearchModeContains:
          for s in wordlist do
            if s.Contains(prompt) then
              filtered.add(s);
      end;

      if filtered.count > 0 then begin
        ForegroundColour(DarkYellow);

        if filtered.count > SearchLimit then
          writeln(
            format(
              'Found %d results (limited to %d):', [
              filtered.Count, SearchLimit
            ]))
        else
          writeln(format('Found %d results:', [filtered.Count]));

        {
        limit := min(filtered.Count - 1, SearchLimit - 1);

        s := '';

        for a:=0 to limit do begin
          if a < limit then
            s := s + filtered[a] + '  |  '
          else
            s := s + filtered[a];
        end;

        writeln(s);
        }

        limit := min(filtered.Count - 1, SearchLimit - 1);

        longest := 0;

        for a:=0 to limit do
          if longest < length(filtered[a]) then
            longest := length(filtered[a]);

        columnWidth := longest + ColumnGap;
        columnCount := max(1, min(MaxItemsPerRow, BufferWidth div columnWidth));
        columnWidth := BufferWidth div columnCount;

        for a:=0 to limit do begin
          startHighlight := pos(prompt, filtered[a]);
          endHighlight := startHighlight + length(prompt);

          if startHighlight > 1 then begin
            ForegroundColour(BoldColour);
            write(copy(filtered[a], 1, startHighlight - 1));
          end;

          ForegroundColour(AccentColour);
          write(copy(filtered[a], startHighlight, length(prompt)));

          ForegroundColour(BoldColour);
          write(copy(filtered[a], endHighlight));

          write(PadRight('', columnWidth - length(filtered[a])));

          { if a mod MaxItemsPerRow = MaxItemsPerRow - 1 then
            writeln; }
        end;

        if (limit + 1) mod MaxItemsPerRow > 0 then
          writeln
      end else begin
        ForegroundColour(RegularColour);
        WriteLn('Found 0 results');
      end;
    end;

    writeln
  until done;

  filtered.Free
end;


{$R *.res}

var
  a: longint;
begin
  hOut := GetStdHandle(STD_OUTPUT_HANDLE);
  DefaultAttr := GetAttr;

  ForegroundColour(AccentColour);

  for a:=0 to high(AsciiArt) do begin
    ForegroundColour(AccentColour);
    Write(AsciiArt[a]);

    ForegroundColour(BoldColour);
    Write('  ');

    case a of
      1: Write(format('%s v%s', [AppName, AppVersion]));
      2: Write('Word Search Utility');
      4: Write('By Hevanafa (Nov 2026)');
    end;

    writeln
  end;

  wordlist := TStringList.create;

  LoadWordList;

  ForegroundColour(AccentColour);
  writeln(format('Lexicon loaded: %s entries', [FormatThousands(wordlist.Count)]));

  ForegroundColour(RegularColour);
  writeln('Type .help for available commands');

  searchMode := SearchModeStartsWith;
  PrintSearchSettings;
  WriteLn;

  if BufferWidth < MinBufferWidth then begin
    ForegroundColour(Yellow);

    writeln(format(
      'The minimum buffer width is %d, yours is %d', [
        MinBufferWidth, BufferWidth
      ]));

    writeln('The results layout may not be displayed correctly');

    writeln
  end;

  MainLoop;

  wordlist.Free;

  ResetColour
end.

