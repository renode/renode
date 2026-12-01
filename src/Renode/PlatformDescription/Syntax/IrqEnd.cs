//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//

#nullable enable

namespace Antmicro.Renode.PlatformDescription.Syntax
{
    public sealed class IrqEnd
    {
        public IrqEnd(string? propertyName, int number)
        {
            PropertyName = propertyName;
            Number = number;
        }

        public IrqEnd WithPropertyName(string propertyName)
        {
            return new IrqEnd(propertyName, Number) { IsIndexed = true };
        }

        public override string ToString()
        {
            return string.Format("[IrqEnd: {0}]", ToShortString());
        }

        public string ToShortString()
        {
            return IsIndexed ? $"{PropertyName}[{Number}]" : PropertyName ?? Number.ToString();
        }

        public override bool Equals(object? obj)
        {
            var other = obj as IrqEnd;
            if(other == null)
            {
                return false;
            }
            return PropertyName == other.PropertyName && Number == other.Number && IsIndexed == other.IsIndexed;
        }

        public override int GetHashCode()
        {
            return System.HashCode.Combine(PropertyName, Number, IsIndexed);
        }

        public string? PropertyName { get; private set; }

        public int Number { get; private set; }

        public bool IsIndexed { get; private set; }

        public static bool operator ==(IrqEnd? a, IrqEnd? b)
        {
            if(a is null)
            {
                return b is null;
            }
            return a.Equals(b);
        }

        public static bool operator !=(IrqEnd? a, IrqEnd? b)
        {
            return !(a == b);
        }
    }

    // the class is there because we are not able to have position aware IEnumerable
}
