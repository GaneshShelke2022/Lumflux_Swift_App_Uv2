package no.nordicsemi.android.mesh.transport;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import no.nordicsemi.android.mesh.ApplicationKey;
import no.nordicsemi.android.mesh.utils.SecureUtils;

/**
 * KIPL 0.13.0+kipl2 (Lumflux Swift 1.2.0): a SIG model application message with any 1- or 2-octet
 * opcode and raw parameters, built by the caller.
 * <p>
 * The library's own Sensor messages take a {@link no.nordicsemi.android.mesh.sensorutils.DeviceProperty}
 * enum, which cannot carry the vendor property ids 0xFF00..0xFF05 of the TRF-02 Input Node, and
 * {@link ApplicationMessage} is package-private, so a raw message has to live in this package. The
 * app builds every parameter byte itself (Scene and Sensor messages, Mesh Model spec), which keeps
 * the bytes in one place where they are unit-tested.
 * <p>
 * Opcodes: 0x00..0x7E (1 octet) and 0x8000..0x83FF (2 octets). {@link
 * no.nordicsemi.android.mesh.utils.MeshParserUtils#getOpCode(int)} encodes a 2-octet opcode correctly
 * only in that range (above it, it would emit 3 octets), and every Scene / Sensor opcode is in it.
 */
@SuppressWarnings("unused")
public class KiplSigModelMessage extends ApplicationMessage {

    private final int mOpCode;

    /**
     * @param appKey     application key the message is encrypted with
     * @param opCode     SIG opcode, 0x00..0x7E or 0x8000..0x83FF
     * @param parameters the message parameters (null or empty for none)
     * @throws IllegalArgumentException for any other opcode
     */
    public KiplSigModelMessage(@NonNull final ApplicationKey appKey,
                               final int opCode,
                               @Nullable final byte[] parameters) {
        super(appKey);
        if (!isSupportedOpCode(opCode)) {
            throw new IllegalArgumentException("Not a 1- or 2-octet SIG opcode the library can encode: 0x"
                    + Integer.toHexString(opCode));
        }
        mOpCode = opCode;
        mParameters = (parameters == null || parameters.length == 0) ? null : parameters;
        assembleMessageParameters();
    }

    /**
     * True for the opcodes this class can send: 1 octet 0x00..0x7E (0x7F is reserved) and 2 octets
     * 0x8000..0x83FF.
     */
    public static boolean isSupportedOpCode(final int opCode) {
        return (opCode >= 0x00 && opCode <= 0x7E) || (opCode >= 0x8000 && opCode <= 0x83FF);
    }

    @Override
    public int getOpCode() {
        return mOpCode;
    }

    @Override
    void assembleMessageParameters() {
        mAid = SecureUtils.calculateK4(mAppKey.getKey());
    }
}
