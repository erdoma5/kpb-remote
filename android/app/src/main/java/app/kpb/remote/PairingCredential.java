package app.kpb.remote;

final class PairingCredential {
    private PairingCredential() { }

    static byte[] parse(String code) {
        String normalized = code.replaceAll("[\\s-]", "");
        if (!normalized.matches("[0-9a-fA-F]{32}")) return null;
        byte[] secret = new byte[16];
        for (int index = 0; index < secret.length; index++) {
            secret[index] = (byte) Integer.parseInt(normalized.substring(index * 2, index * 2 + 2), 16);
        }
        return secret;
    }

    static String hex(byte[] credential) {
        StringBuilder hex = new StringBuilder(credential.length * 2);
        for (byte value : credential) {
            hex.append(Character.forDigit((value >> 4) & 15, 16));
            hex.append(Character.forDigit(value & 15, 16));
        }
        return hex.toString();
    }
}
