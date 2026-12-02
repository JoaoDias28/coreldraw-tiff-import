using System;
using System.Collections.Generic;
using System.IO;

namespace ImportarTiff
{
    internal sealed class Tiff
    {
        public long Width;
        public long Height;
        public double DpiX;
        public double DpiY;

        public static Tiff Read(string path)
        {
            using (var reader = new BinaryReader(File.OpenRead(path)))
            {
                ushort byteOrder = reader.ReadUInt16();
                if (byteOrder != 0x4949 && byteOrder != 0x4d4d)
                    throw new InvalidDataException("O Ghostscript não produziu um TIFF reconhecível.");

                bool bigEndian = byteOrder == 0x4d4d;
                ushort Read16() => bigEndian
                    ? (ushort)((reader.ReadByte() << 8) | reader.ReadByte())
                    : reader.ReadUInt16();
                uint Read32() => bigEndian
                    ? ((uint)Read16() << 16) | Read16()
                    : reader.ReadUInt32();

                if (Read16() != 42) throw new InvalidDataException("Era esperado um TIFF clássico.");
                reader.BaseStream.Position = Read32();
                int count = Read16();
                var scalars = new Dictionary<int, uint>();
                var resolutions = new Dictionary<int, double>();

                for (int index = 0; index < count; index++)
                {
                    int tag = Read16();
                    int type = Read16();
                    uint items = Read32();
                    long next = reader.BaseStream.Position + 4;
                    if (tag == 34675 && type == 7 && items >= 128)
                    {
                        long profile = Read32();
                        if (profile <= reader.BaseStream.Length - items)
                            scalars[tag] = items;
                    }
                    else if (items == 1 && (type == 3 || type == 4))
                    {
                        scalars[tag] = type == 3 ? Read16() : Read32();
                    }
                    else if (items == 1 && type == 5 && (tag == 282 || tag == 283))
                    {
                        reader.BaseStream.Position = Read32();
                        uint numerator = Read32();
                        uint denominator = Read32();
                        if (denominator != 0) resolutions[tag] = (double)numerator / denominator;
                    }
                    reader.BaseStream.Position = next;
                }

                if (Read32() != 0 || !scalars.TryGetValue(262, out uint photometric) || photometric != 5 ||
                    !scalars.TryGetValue(277, out uint samples) || samples != 4 ||
                    !scalars.TryGetValue(296, out uint units) || units != 2 || !scalars.ContainsKey(34675) ||
                    !scalars.TryGetValue(256, out uint width) || !scalars.TryGetValue(257, out uint height) ||
                    !resolutions.TryGetValue(282, out double dpiX) || !resolutions.TryGetValue(283, out double dpiY))
                    throw new InvalidDataException("Era esperado um TIFF de uma página, CMYK, com perfil ICC e resolução em ppp.");

                return new Tiff { Width = width, Height = height, DpiX = dpiX, DpiY = dpiY };
            }
        }
    }
}
