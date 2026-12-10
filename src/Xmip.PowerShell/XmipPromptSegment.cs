namespace Xmip.PowerShell;

/// <summary>A prompt-safe rendering of the latest operator snapshot: the parts
/// in order, each in its color, and the whole as one line of text.</summary>
public sealed record XmipPromptSegment(IReadOnlyList<XmipPromptPart> Parts)
{
    /// <summary>The whole segment as text, for anything that wants a line.</summary>
    public string Text => string.Create(Length(Parts), Parts, static (line, parts) =>
    {
        foreach (XmipPromptPart part in parts)
        {
            part.Text.CopyTo(line);
            line = line[part.Text.Length..];
        }
    });

    /// <summary>The first part's color, the segment's color when it is one word.</summary>
    public ConsoleColor Color => Parts.Count > 0 ? Parts[0].Color : ConsoleColor.DarkGray;

    /// <summary>A segment of one part.</summary>
    public static XmipPromptSegment Plain(string text, ConsoleColor color)
    {
        return new XmipPromptSegment([new XmipPromptPart(text, color)]);
    }

    private static int Length(IReadOnlyList<XmipPromptPart> parts)
    {
        int length = 0;

        foreach (XmipPromptPart part in parts)
        {
            length += part.Text.Length;
        }

        return length;
    }
}
