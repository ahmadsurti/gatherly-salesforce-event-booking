/**
 * Draws the QR code of a ticket link without sending the link to any website.
 * Byte mode, error correction M, versions 1 to 6 (a link of up to 106 characters, a 41 x 41 grid at most).
 * Two outputs, neither needs a hosted picture (a site guest cannot publish files): rows() for the ticket page, which draws them,
 * and html() for emails, a table of coloured cells that every mail app shows.
 * GatherlyQrTest checks the grid against fingerprints of grids that an independent QR reader accepted.
 *
 * Who calls it: only GatherlyTicket (encode, then rows for the ticket page or html for an email). Text longer than 106 characters
 * is refused, so the ticket link must stay short.
 */
public without sharing class GatherlyQr {
    // index 0 = version 1. Error correction M: all blocks of a version are the same size for versions 1 to 6.
    private static final List<Integer> EC_PER_BLOCK = new List<Integer>{ 10, 16, 26, 18, 24, 16 };
    private static final List<Integer> BLOCKS = new List<Integer>{ 1, 1, 1, 2, 2, 4 };
    private static final List<Integer> DATA_PER_BLOCK = new List<Integer>{ 16, 28, 44, 32, 43, 27 };
    private static final List<Integer> ALIGN_AT = new List<Integer>{ 0, 18, 22, 26, 30, 34 }; // second alignment centre, 0 = none
    private static final String HEX = '0123456789abcdef';
    private static final Integer QUIET = 4; // blank modules around the code

    private static List<Integer> exp;
    private static List<Integer> log;

    public class Grid {
        public Integer n;
        public List<Integer> m; // 1 = dark, row after row
        public List<Boolean> fixed; // function patterns: never data, never masked
    }

    // ---------------------------------------------------------------- 1. data

    private static List<Integer> utf8(String text) {
        String h = EncodingUtil.convertToHex(Blob.valueOf(text));
        List<Integer> out = new List<Integer>();
        for (Integer i = 0; i < h.length(); i += 2) {
            out.add(HEX.indexOf(h.substring(i, i + 1)) * 16 + HEX.indexOf(h.substring(i + 1, i + 2)));
        }
        return out;
    }

    private static void field() {
        if (exp != null) {
            return;
        }
        exp = new List<Integer>(512);
        log = new List<Integer>(256);
        Integer x = 1;
        for (Integer i = 0; i < 255; i++) {
            exp[i] = x;
            log[x] = i;
            x = x << 1;
            if (x >= 256) {
                x = x ^ 285;
            }
        }
        for (Integer i = 255; i < 512; i++) {
            exp[i] = exp[i - 255];
        }
    }

    private static Integer mul(Integer a, Integer b) {
        return a == 0 || b == 0 ? 0 : exp[log[a] + log[b]];
    }

    /** The Reed-Solomon check bytes of one block. */
    private static List<Integer> checkBytes(List<Integer> data, Integer count) {
        List<Integer> gen = new List<Integer>{ 1 };
        for (Integer i = 0; i < count; i++) {
            List<Integer> next = new List<Integer>();
            for (Integer j = 0; j <= gen.size(); j++) {
                next.add(0);
            }
            for (Integer j = 0; j < gen.size(); j++) {
                next[j] = next[j] ^ gen[j];
                next[j + 1] = next[j + 1] ^ mul(gen[j], exp[i]);
            }
            gen = next;
        }
        List<Integer> rem = new List<Integer>();
        for (Integer i = 0; i < count; i++) {
            rem.add(0);
        }
        for (Integer d : data) {
            Integer factor = d ^ rem[0];
            rem.remove(0);
            rem.add(0);
            for (Integer i = 0; i < count; i++) {
                rem[i] = rem[i] ^ mul(gen[i + 1], factor);
            }
        }
        return rem;
    }

    /** Message bytes plus check bytes, interleaved the way the standard wants. */
    private static List<Integer> codewords(String text, Integer version) {
        List<Integer> bytes = utf8(text);
        Integer v = version - 1;
        Integer total = BLOCKS[v] * DATA_PER_BLOCK[v];

        List<Integer> bits = new List<Integer>();
        pushBits(bits, 4, 4); // byte mode
        pushBits(bits, bytes.size(), 8);
        for (Integer b : bytes) {
            pushBits(bits, b, 8);
        }
        for (Integer i = 0; i < 4 && bits.size() < total * 8; i++) {
            bits.add(0);
        }
        while (Math.mod(bits.size(), 8) != 0) {
            bits.add(0);
        }
        List<Integer> data = new List<Integer>();
        for (Integer i = 0; i < bits.size(); i += 8) {
            Integer b = 0;
            for (Integer k = 0; k < 8; k++) {
                b = (b << 1) | bits[i + k];
            }
            data.add(b);
        }
        Boolean pad = true;
        while (data.size() < total) {
            data.add(pad ? 236 : 17);
            pad = !pad;
        }

        List<List<Integer>> parts = new List<List<Integer>>();
        List<List<Integer>> checks = new List<List<Integer>>();
        for (Integer b = 0; b < BLOCKS[v]; b++) {
            List<Integer> block = new List<Integer>();
            for (Integer i = 0; i < DATA_PER_BLOCK[v]; i++) {
                block.add(data[b * DATA_PER_BLOCK[v] + i]);
            }
            parts.add(block);
            checks.add(checkBytes(block, EC_PER_BLOCK[v]));
        }
        List<Integer> out = new List<Integer>();
        for (Integer i = 0; i < DATA_PER_BLOCK[v]; i++) {
            for (List<Integer> block : parts) {
                out.add(block[i]);
            }
        }
        for (Integer i = 0; i < EC_PER_BLOCK[v]; i++) {
            for (List<Integer> c : checks) {
                out.add(c[i]);
            }
        }
        return out;
    }

    private static void pushBits(List<Integer> bits, Integer value, Integer count) {
        for (Integer i = count - 1; i >= 0; i--) {
            bits.add((value >> i) & 1);
        }
    }

    // ---------------------------------------------------------------- 2. grid

    public static Grid encode(String text) {
        field();
        Integer version = 0;
        for (Integer v = 1; v <= 6 && version == 0; v++) {
            if (utf8(text).size() <= BLOCKS[v - 1] * DATA_PER_BLOCK[v - 1] - 2) {
                version = v;
            }
        }
        if (version == 0) {
            throw new IllegalArgumentException('That text is too long for a ticket QR code.');
        }
        List<Integer> code = codewords(text, version);

        Grid g = new Grid();
        g.n = 17 + 4 * version;
        g.m = new List<Integer>();
        g.fixed = new List<Boolean>();
        for (Integer i = 0; i < g.n * g.n; i++) {
            g.m.add(0);
            g.fixed.add(false);
        }
        drawPatterns(g, version);
        drawFormat(g, 0);
        placeData(g, code);

        Integer bestMask = 0;
        Integer bestScore = -1;
        for (Integer mask = 0; mask < 8; mask++) {
            applyMask(g, mask);
            drawFormat(g, mask);
            Integer score = penalty(g);
            applyMask(g, mask); // the same xor takes it off again
            if (bestScore < 0 || score < bestScore) {
                bestScore = score;
                bestMask = mask;
            }
        }
        applyMask(g, bestMask);
        drawFormat(g, bestMask);
        return g;
    }

    private static void setFixed(Grid g, Integer x, Integer y, Boolean dark) {
        if (x >= 0 && x < g.n && y >= 0 && y < g.n) {
            g.m[y * g.n + x] = dark ? 1 : 0;
            g.fixed[y * g.n + x] = true;
        }
    }

    private static void drawPatterns(Grid g, Integer version) {
        Integer n = g.n;
        for (Integer i = 0; i < n; i++) {
            Boolean lit = Math.mod(i, 2) == 0;
            setFixed(g, 6, i, lit);
            setFixed(g, i, 6, lit);
        }
        List<List<Integer>> corners = new List<List<Integer>>{ new List<Integer>{ 3, 3 }, new List<Integer>{ n - 4, 3 }, new List<Integer>{ 3, n - 4 } };
        for (List<Integer> c : corners) {
            for (Integer dy = -4; dy <= 4; dy++) {
                for (Integer dx = -4; dx <= 4; dx++) {
                    Integer dist = Math.max(Math.abs(dx), Math.abs(dy));
                    setFixed(g, c[0] + dx, c[1] + dy, dist != 2 && dist != 4);
                }
            }
        }
        Integer second = ALIGN_AT[version - 1];
        if (second > 0) {
            List<Integer> centres = new List<Integer>{ 6, second };
            for (Integer a = 0; a < 2; a++) {
                for (Integer b = 0; b < 2; b++) {
                    if ((a == 0 && b == 0) || (a == 0 && b == 1) || (a == 1 && b == 0)) {
                        continue; // those three would sit on a finder pattern
                    }
                    for (Integer dy = -2; dy <= 2; dy++) {
                        for (Integer dx = -2; dx <= 2; dx++) {
                            setFixed(g, centres[a] + dx, centres[b] + dy, Math.max(Math.abs(dx), Math.abs(dy)) != 1);
                        }
                    }
                }
            }
        }
    }

    /** Error correction level M is 00; the mask number follows; ten check bits and a fixed xor pattern. */
    private static void drawFormat(Grid g, Integer mask) {
        Integer n = g.n;
        Integer data = mask; // (00 << 3) | mask
        Integer rem = data;
        for (Integer i = 0; i < 10; i++) {
            rem = (rem << 1) ^ ((rem >> 9) * 1335);
        }
        Integer bits = ((data << 10) | rem) ^ 21522;
        for (Integer i = 0; i <= 5; i++) {
            setFixed(g, 8, i, ((bits >> i) & 1) == 1);
        }
        setFixed(g, 8, 7, ((bits >> 6) & 1) == 1);
        setFixed(g, 8, 8, ((bits >> 7) & 1) == 1);
        setFixed(g, 7, 8, ((bits >> 8) & 1) == 1);
        for (Integer i = 9; i < 15; i++) {
            setFixed(g, 14 - i, 8, ((bits >> i) & 1) == 1);
        }
        for (Integer i = 0; i < 8; i++) {
            setFixed(g, n - 1 - i, 8, ((bits >> i) & 1) == 1);
        }
        for (Integer i = 8; i < 15; i++) {
            setFixed(g, 8, n - 15 + i, ((bits >> i) & 1) == 1);
        }
        setFixed(g, 8, n - 8, true); // the one module that is always dark
    }

    private static void placeData(Grid g, List<Integer> code) {
        Integer n = g.n;
        Integer i = 0;
        for (Integer right = n - 1; right >= 1; right -= 2) {
            if (right == 6) {
                right = 5;
            }
            for (Integer vert = 0; vert < n; vert++) {
                for (Integer j = 0; j < 2; j++) {
                    Integer x = right - j;
                    Boolean upward = ((right + 1) & 2) == 0;
                    Integer y = upward ? n - 1 - vert : vert;
                    if (!g.fixed[y * n + x] && i < code.size() * 8) {
                        g.m[y * n + x] = (code[i >> 3] >> (7 - (i & 7))) & 1;
                        i++;
                    }
                }
            }
        }
    }

    private static void applyMask(Grid g, Integer mask) {
        Integer n = g.n;
        List<Integer> third = new List<Integer>(); // x / 3 without division
        Integer q = 0;
        for (Integer i = 0; i < n; i++) {
            third.add(q);
            if (Math.mod(i, 3) == 2) {
                q++;
            }
        }
        for (Integer y = 0; y < n; y++) {
            for (Integer x = 0; x < n; x++) {
                if (g.fixed[y * n + x]) {
                    continue;
                }
                Boolean flip;
                if (mask == 0) {
                    flip = Math.mod(x + y, 2) == 0;
                } else if (mask == 1) {
                    flip = Math.mod(y, 2) == 0;
                } else if (mask == 2) {
                    flip = Math.mod(x, 3) == 0;
                } else if (mask == 3) {
                    flip = Math.mod(x + y, 3) == 0;
                } else if (mask == 4) {
                    flip = Math.mod(third[x] + (y >> 1), 2) == 0;
                } else if (mask == 5) {
                    flip = Math.mod(x * y, 2) + Math.mod(x * y, 3) == 0;
                } else if (mask == 6) {
                    flip = Math.mod(Math.mod(x * y, 2) + Math.mod(x * y, 3), 2) == 0;
                } else {
                    flip = Math.mod(Math.mod(x + y, 2) + Math.mod(x * y, 3), 2) == 0;
                }
                if (flip) {
                    g.m[y * n + x] = g.m[y * n + x] ^ 1;
                }
            }
        }
    }

    /** The standard's four penalty rules; the mask with the lowest total wins. */
    private static Integer penalty(Grid g) {
        Integer n = g.n;
        Integer p = 0;
        Integer dark = 0;
        for (Integer c : g.m) {
            dark += c;
        }
        for (Integer dir = 0; dir < 2; dir++) {
            for (Integer a = 0; a < n; a++) {
                Integer run = 0;
                Integer prev = -1;
                Integer window = 0;
                for (Integer i = 0; i < n; i++) {
                    Integer c = dir == 0 ? g.m[a * n + i] : g.m[i * n + a];
                    if (c == prev) {
                        run++;
                    } else {
                        if (run >= 5) {
                            p += 3 + run - 5;
                        }
                        run = 1;
                        prev = c;
                    }
                    window = ((window << 1) | c) & 2047;
                    if (i >= 10 && (window == 1488 || window == 93)) {
                        p += 40; // 1011101 with four light modules on one side
                    }
                }
                if (run >= 5) {
                    p += 3 + run - 5;
                }
            }
        }
        for (Integer y = 0; y < n - 1; y++) {
            for (Integer x = 0; x < n - 1; x++) {
                Integer c = g.m[y * n + x];
                if (c == g.m[y * n + x + 1] && c == g.m[(y + 1) * n + x] && c == g.m[(y + 1) * n + x + 1]) {
                    p += 3;
                }
            }
        }
        Integer total = n * n;
        Integer off = Math.abs(dark * 20 - total * 10);
        Integer k = 0;
        while ((k + 1) * total <= off) {
            k++;
        }
        return p + 10 * k;
    }

    /** One text line of 0 and 1 per row: lets a test compare the grid with another encoder. */
    public static List<String> rows(Grid g) {
        List<String> out = new List<String>();
        for (Integer y = 0; y < g.n; y++) {
            List<String> r = new List<String>();
            for (Integer x = 0; x < g.n; x++) {
                r.add(String.valueOf(g.m[y * g.n + x]));
            }
            out.add(String.join(r, ''));
        }
        return out;
    }

    // ---------------------------------------------------------------- 3. email

    private static Boolean dark(Grid g, Integer x, Integer y) {
        return x >= 0 && x < g.n && y >= 0 && y < g.n && g.m[y * g.n + x] == 1;
    }

    /**
     * The code as an HTML table: a run of equal modules in a row is one cell, so it stays small (about 25 KB). px = pixels per module.
     * Only dark cells are coloured (the table sits on white). The field that holds it is a Rich Text field, because an email merge
     * escapes plain text but passes rich text through; the rich text cleaner drops bgcolor, so the colour is an inline style.
     */
    public static String html(Grid g, Integer px) {
        Integer edge = g.n + QUIET;
        List<String> out = new List<String>{ '<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="border-collapse:collapse;margin:0 auto;background-color:#ffffff">' };
        for (Integer y = -QUIET; y < edge; y++) {
            out.add('<tr>');
            Integer x = -QUIET;
            while (x < edge) {
                Boolean d = dark(g, x, y);
                Integer run = 1;
                while (x + run < edge && dark(g, x + run, y) == d) {
                    run++;
                }
                out.add('<td colspan="' + run + '" width="' + (run * px) + '" height="' + px + '"' + (d ? ' style="background-color:#000000"' : '') + '></td>');
                x += run;
            }
            out.add('</tr>');
        }
        out.add('</table>');
        return String.join(out, '');
    }
}
