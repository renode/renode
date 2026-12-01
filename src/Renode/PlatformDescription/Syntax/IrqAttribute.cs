//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//

using System.Collections.Generic;
using System.Linq;

#nullable enable

namespace Antmicro.Renode.PlatformDescription.Syntax
{
    public sealed class IrqAttribute : Attribute
    {
        public static IEnumerable<Attribute> Flatten(IEnumerable<Attribute> attributes)
        {
            static IEnumerable<SingleOrMultiIrqEnd> SplitEnds(SingleOrMultiIrqEnd group) =>
                group.Ends.Select(end => group.WithEnds(new[] { end }));

            var multiplexedAttributes = attributes.OfType<IrqAttribute>();
            var result = new Dictionary<SingleOrMultiIrqEnd, List<IrqAttribute>>();
            foreach(var multiplexedAttribute in multiplexedAttributes)
            {
                var sourcesAsArray = multiplexedAttribute.Sources!.SelectMany(SplitEnds).ToArray();
                foreach(var attribute in multiplexedAttribute.Destinations)
                {
                    // Irq -> none removes all previous connections for that source
                    if(attribute.DestinationPeripheral == null)
                    {
                        foreach(var source in sourcesAsArray)
                        {
                            if(result.TryGetValue(source, out var list))
                            {
                                list.Clear();
                            }
                        }
                        continue;
                    }
                    var destinationsAsArray = attribute.Destinations.SelectMany(SplitEnds).ToArray();
                    for(var i = 0; i < sourcesAsArray.Length; i++)
                    {
                        var source = sourcesAsArray[i];
                        if(!result.TryGetValue(source, out var connections))
                        {
                            connections = [];
                            result.Add(source, connections);
                        }
                        connections.Add(multiplexedAttribute.SingleAttributeWithInheritedPosition(source, attribute.DestinationPeripheral, destinationsAsArray[i]));
                    }
                }
            }
            return attributes.Except(multiplexedAttributes).Concat(result.Values.SelectMany(v => v)).ToArray();
        }

        public IrqAttribute(IEnumerable<SingleOrMultiIrqEnd>? sources, IEnumerable<IrqDestinations> destinations)
        {
            Sources = sources;
            Destinations = destinations;
        }

        public IrqAttribute SingleAttributeWithInheritedPosition(SingleOrMultiIrqEnd source, IrqReceiver? destinationPeripheral, SingleOrMultiIrqEnd? destination)
        {
            // Shallow copy, points to the original Entry and StartPosition
            var copy = (IrqAttribute)MemberwiseClone();
            copy.Sources = new[] { source };
            copy.Destinations = new[] { new IrqDestinations(destinationPeripheral, destination == null ? null : new[] { destination }) };
            return copy;
        }

        public void SetDefaultSource(string propertyName)
        {
            Sources = new[] { new SingleOrMultiIrqEnd(new[] { new IrqEnd(propertyName, 0) }).SetPos(StartPosition, Length) };
        }

        public override string ToString()
        {
            if(Sources == null)
            {
                return "";
            }
            return $"{Sources.Select(x => x.ToString()).Aggregate((x, y) => x + "," + y)} -> {PrettyPrintDestinations(Destinations)}";
        }

        public override IEnumerable<object> Visit()
        {
            var sourceOrEmpty = Sources ?? Enumerable.Empty<SingleOrMultiIrqEnd>();
            if(Destinations != null)
            {
                return sourceOrEmpty.Cast<object>().Concat(Destinations);
            }
            return sourceOrEmpty;
        }

        public IEnumerable<SingleOrMultiIrqEnd>? Sources { get; private set; }

        public IEnumerable<IrqDestinations> Destinations { get; private set; }

        private static string? PrettyPrintDestinations(IEnumerable<IrqDestinations> destinations)
        {
            if(destinations.Count() == 1)
            {
                return destinations.ToString();
            }
            return destinations.Select(x => x.ToString()).Aggregate((x, y) => x + " | " + y);
        }
    }
}
