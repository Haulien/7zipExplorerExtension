namespace SevenZipMenu;

/// <summary>Bits of 7-Zip's ContextMenu setting (7-Zip source: CPP/7zip/UI/Explorer/ContextMenuFlags.h).</summary>
internal static class MenuFlags
{
    public const uint Extract = 1u << 0;
    public const uint ExtractHere = 1u << 1;
    public const uint ExtractTo = 1u << 2;
    public const uint Test = 1u << 4;
    public const uint Open = 1u << 5;
    public const uint Compress = 1u << 8;
    public const uint CompressTo7z = 1u << 9;
    public const uint CompressEmail = 1u << 10;
    public const uint CompressTo7zEmail = 1u << 11;
    public const uint CompressToZip = 1u << 12;
    public const uint CompressToZipEmail = 1u << 13;
}
