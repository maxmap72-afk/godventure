"""Translates AGS dialogs (the dialog scripts stored in Game.agf) into AdvScript `dialog` blocks.

AGS dialog script                      AdvScript
@S ... return                          on start: ...  (then the options are shown)
@3 (option 3)                          option o3 "text" [hidden] [silent]: ...
Peter: text   /  player: / narrator:   peter: text
return                                 (end of the option: the options are shown again)
stop                                   end
goto-dialog N  /  goto-previous        dialog dialogN  /  back
option-on N / option-off[-forever] N   option on|off DIALOG.oN
new-room N                             goto roomN + end
indented lines (AGS script)            translated like any other script; return
                                       RUN_DIALOG_STOP_DIALOG -> end, RUN_DIALOG_GOTO_PREVIOUS -> back
"""

import re

import ags_script as S

CMD = re.compile(r"^(goto-dialog|goto-previous|option-on|option-off-forever|option-off|new-room|run-script|return|stop)\b\s*(.*)$")
SPEECH = re.compile(r"^([A-Za-z_]\w*)\s*:\s?(.*)$")
SECTION = re.compile(r"^@(S|\d+)\b")


def dialog_id(name):
    return S.snake(S.strip_prefix(name, "d"))


def _quote(text):
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


class DialogTranslator:
    def __init__(self, game, tr):
        self.tr = tr
        self.by_number = {d.get("id", i): dialog_id(d["name"]) for i, d in enumerate(game.dialogs)}
        self.chars = {"player": "player", "narrator": "narrator"}
        for c in game.characters:
            self.chars[S.strip_prefix(c["script_name"], "c").lower()] = S.char_id(c["script_name"])
            self.chars[c["script_name"].lower()] = S.char_id(c["script_name"])

    # parsing -----------------------------------------------------------------
    @staticmethod
    def sections(script):
        """{"S" or option number: [("say", who, text) | ("cmd", name, arg) | ("code", src)]}"""
        out, cur, code = {}, None, []

        def flush():
            if code and cur is not None and any(l.strip() for l in code):
                out[cur].append(("code", "\n".join(code)))
            code.clear()

        for line in script.splitlines():
            if line[:1] in (" ", "\t"):
                code.append(line)
                continue
            text = re.sub(r"\s*//.*$", "", line).strip()
            if not text:
                code.append(line)
                continue
            m = SECTION.match(text)
            if m:
                flush()
                cur = m.group(1) if m.group(1) == "S" else int(m.group(1))
                out[cur] = []
                continue
            if cur is None:
                continue
            flush()
            m = CMD.match(text)
            if m:
                out[cur].append(("cmd", m.group(1), m.group(2).strip()))
                continue
            m = SPEECH.match(text)
            if m:
                out[cur].append(("say", m.group(1), re.sub(r"^&\d+\s*", "", m.group(2).strip())))
                continue
            out[cur].append(("todo", text))
        flush()
        return out

    # translation ---------------------------------------------------------------
    def target(self, arg):
        arg = arg.strip()
        if arg.isdigit():
            return self.by_number.get(int(arg))
        return dialog_id(arg) if arg else None

    def code(self, src, ind):
        try:
            prog = S.Parser("function __dialog_code() {\n%s\n}" % src).program()
            body = prog["functions"]["__dialog_code"]["body"]
        except Exception:
            return self.tr.todo_lines(src, ind)
        self.tr.in_dialog = True
        try:
            return self.tr.block(body, ind)
        finally:
            self.tr.in_dialog = False

    def section(self, did, items, ind):
        out = []
        for item in items:
            kind = item[0]
            if kind == "say":
                who = self.chars.get(item[1].lower())
                if who:
                    out.append(ind + "%s: %s" % (who, item[2]))
                    self.tr.translated += 1
                else:
                    out += self.tr.todo_lines("%s: %s" % (item[1], item[2]), ind)
            elif kind == "code":
                out += self.code(item[1], ind)
            elif kind == "todo":
                out += self.tr.todo_lines(item[1], ind)
            else:
                name, arg = item[1], item[2]
                if name == "return":
                    break
                if name == "stop":
                    out.append(ind + "end")
                    break
                if name == "goto-previous":
                    out.append(ind + "back")
                    break
                if name == "goto-dialog":
                    t = self.target(arg)
                    if t:
                        out.append(ind + "dialog %s" % t)
                    else:
                        out += self.tr.todo_lines("goto-dialog " + arg, ind)
                    break
                if name in ("option-on", "option-off", "option-off-forever") and arg.isdigit():
                    out.append(ind + "option %s %s.o%s" % ("on" if name == "option-on" else "off", did, arg))
                elif name == "new-room" and arg.isdigit():
                    out += [ind + "goto room%s" % arg, ind + "end"]
                    break
                else:
                    out += self.tr.todo_lines("%s %s" % (name, arg), ind)
        return out

    def dialog(self, d):
        did = dialog_id(d["name"])
        secs = self.sections(d["script"] or "")
        lines = ["dialog %s:" % did]
        start = self.section(did, secs.get("S", []), "        ")
        if [l for l in start if not l.strip().startswith("#")]:
            lines += ["    on start:"] + start + [""]
        elif start:
            lines += ["    on start:"] + start + ["        wait 0", ""]
        n = 0
        for num, opt in enumerate(d["options"], 1):
            text = (opt["text"] or "").strip()
            if not text:
                continue
            n += 1
            flags = ("" if opt["show"] else " hidden") + ("" if opt["say"] else " silent")
            lines.append("    option o%d %s%s:" % (num, _quote(text), flags))
            body = self.section(did, secs.get(num, []), "        ")
            if not [l for l in body if not l.strip().startswith("#")]:
                body.append("        wait 0")
            lines += body + [""]
        return lines if n else None


def translate_dialogs(game, tr):
    """Returns (lines of dialogs.adv, ids of the dialogs written)."""
    dt = DialogTranslator(game, tr)
    lines = ["# Dialogs imported from AGS (Game.agf)",
             "# Untranslated code is kept as '# TODO AGS:' comments.", ""]
    ids = []
    for d in game.dialogs:
        block = dt.dialog(d)
        if block:
            lines += block
            ids.append(dialog_id(d["name"]))
    return lines, ids
