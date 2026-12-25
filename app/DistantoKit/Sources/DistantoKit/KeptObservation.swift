#if canImport(ObjectiveC)
    public import Foundation

    /// A key-value observation together with the object observed. `NSKeyValueObservation` does not keep
    /// the object: one nobody else keeps (a `TKSmartCardSlot` looked up by its name) is released after
    /// its first value and never reports a change.
    public struct KeptObservation<Object: NSObject> {
        public let object: Object
        private let observation: NSKeyValueObservation

        /// - Parameter observe: starts observing the object.
        public init(of object: Object, observe: (Object) -> NSKeyValueObservation) {
            self.object = object
            observation = observe(object)
        }
    }
#endif
