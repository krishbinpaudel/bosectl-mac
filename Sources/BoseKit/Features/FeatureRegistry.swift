/// Every feature BoseKit knows. A session instantiates each one whose
/// requirements the connected device meets. Adding a feature = one line here.
public enum FeatureRegistry {
    public static let all: [any Feature.Type] = [
        ProductInfo.self,
        Battery.self,
        AudioSource.self,
        NoiseModes.self,
        Equalizer.self,
        Sidetone.self,
        Multipoint.self,
        PairingMode.self,
        Power.self,
    ]
}
