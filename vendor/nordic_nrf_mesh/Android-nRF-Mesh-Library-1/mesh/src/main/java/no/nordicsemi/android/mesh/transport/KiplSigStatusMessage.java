package no.nordicsemi.android.mesh.transport;

import androidx.annotation.NonNull;

/**
 * KIPL 0.13.0+kipl2 (Lumflux Swift 1.2.0): a received SIG status kept as opcode + raw parameters.
 * <p>
 * {@link DefaultNoOperationMessageState} hands this up instead of the library's own status class when
 * that class throws while parsing (for example a Sensor Cadence Status of a vendor property, which the
 * library's SensorCadence cannot size). The app parses every Scene and Sensor status itself from the
 * raw parameters, so nothing is lost.
 */
public final class KiplSigStatusMessage extends ApplicationStatusMessage {

    private final int mOpCode;

    public KiplSigStatusMessage(@NonNull final AccessMessage message) {
        super(message);
        this.mMessage = message;
        this.mParameters = message.getParameters();
        this.mOpCode = message.getOpCode();
        parseStatusParameters();
    }

    @Override
    void parseStatusParameters() {
        // raw on purpose: the parameters are parsed by the app
    }

    @Override
    public int getOpCode() {
        return mOpCode;
    }
}
