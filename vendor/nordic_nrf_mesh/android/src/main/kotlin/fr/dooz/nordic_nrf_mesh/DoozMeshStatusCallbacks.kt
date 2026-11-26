package fr.dooz.nordic_nrf_mesh

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import no.nordicsemi.android.mesh.MeshStatusCallbacks
import no.nordicsemi.android.mesh.transport.*

class DoozMeshStatusCallbacks(var eventSink: EventChannel.EventSink?): MeshStatusCallbacks {
    private val tag: String = DoozMeshStatusCallbacks::class.java.simpleName

    override fun onMeshMessageProcessed(dst: Int, meshMessage: MeshMessage) {
        Log.d(tag, "onMeshMessageProcessed to " + dst.toString())
    }

    override fun onMeshMessageReceived(src: Int, meshMessage: MeshMessage) {
        Log.d(tag, "onMeshMessageReceived")

        when (meshMessage) {
            is ConfigCompositionDataStatus -> {
                Log.d(tag, "received a ConfigCompositionDataStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigCompositionDataStatus",
                            "source" to src,
                            "meshMessage" to mapOf(
                                    "source" to meshMessage.src,
                                    "destination" to meshMessage.dst
                            )
                    ))
                }
            }
            is ConfigAppKeyStatus -> {
                Log.d(tag, "received a ConfigAppKeyStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigAppKeyStatus",
                            "source" to src,
                            "meshMessage" to mapOf(
                                    "source" to meshMessage.src,
                                    "destination" to meshMessage.dst
                            ),
                            // KIPL 0.13.0+kipl1 (C-11): the status code (0x00 = success) and the AppKey index
                            "statusCode" to meshMessage.statusCode,
                            "appKeyIndex" to meshMessage.appKeyIndex
                    ))
                }
            }
            is GenericOnOffStatus -> {
                Log.d(tag, "received a GenericOnOffStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onGenericOnOffStatus",
                            "source" to meshMessage.src,
                            "presentState" to meshMessage.presentState,
                            "targetState" to meshMessage.targetState,
                            "transitionResolution" to meshMessage.transitionResolution,
                            "transitionSteps" to meshMessage.transitionSteps
                    ))
                }
            }
            is GenericLevelStatus -> {
                Log.d(tag, "received a GenericLevelStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onGenericLevelStatus",
                            "level" to meshMessage.presentLevel,
                            "targetLevel" to meshMessage.targetLevel,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "transitionResolution" to meshMessage.transitionResolution,
                            "transitionSteps" to meshMessage.transitionSteps
                    ))
                }
            }
            is DoozScenarioStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onDoozScenarioStatus",
                            "scenarioId" to meshMessage.scenarioId,
                            "command" to meshMessage.command,
                            "io" to meshMessage.io,
                            "isActive" to meshMessage.isActive,
                            "unused" to meshMessage.unused,
                            "value" to meshMessage.value,
                            "transition" to meshMessage.transition,
                            "startAt" to meshMessage.startAt,
                            "duration" to meshMessage.duration,
                            "daysInWeek" to meshMessage.daysInWeek,
                            "correlation" to meshMessage.correlation,
                            "extra" to meshMessage.extra,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is DoozEpochStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onDoozEpochStatus",
                            "packed" to meshMessage.packed,
                            "epoch" to meshMessage.epoch,
                            "correlation" to meshMessage.correlation,
                            "extra" to meshMessage.extra,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is MagicLevelSetStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onMagicLevelSetStatus",
                            "io" to meshMessage.io,
                            "index" to meshMessage.index,
                            "value" to meshMessage.value,
                            "correlation" to meshMessage.correlation,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is MagicLevelGetStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onMagicLevelGetStatus",
                            "io" to meshMessage.io,
                            "index" to meshMessage.index,
                            "value" to meshMessage.value,
                            "correlation" to meshMessage.correlation,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is ConfigModelAppStatus -> {
                Log.d(tag, "received a ConfigModelAppStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigModelAppStatus",
                            "elementAddress" to meshMessage.elementAddress,
                            "modelId" to meshMessage.modelIdentifier,
                            "appKeyIndex" to meshMessage.appKeyIndex,
                            // KIPL 0.13.0+kipl1 (C-11): a failed bind must not look like a success
                            "source" to meshMessage.src,
                            "statusCode" to meshMessage.statusCode,
                            "isSuccessful" to meshMessage.isSuccessful
                    ))
                }
            }
            is ConfigModelSubscriptionStatus -> {
                Log.d(tag, "received a ConfigModelSubscriptionStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigModelSubscriptionStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "elementAddress" to meshMessage.elementAddress,
                            "subscriptionAddress" to meshMessage.subscriptionAddress,
                            "modelIdentifier" to meshMessage.modelIdentifier,
                            "isSuccessful" to meshMessage.isSuccessful,
                            // KIPL 0.13.0+kipl2: the status code (0x00 = success), as for the other config statuses
                            "statusCode" to meshMessage.statusCode
                    ))
                }
            }
            // KIPL 0.13.0+kipl2 (Lumflux 1.2.0): every Scene and Sensor status goes to Dart as opcode + raw
            // parameters ("onSigModelStatus"); the app parses them (the library's Sensor parsers are wrong for
            // vendor property ids). KiplSigStatusMessage = a status the library could not parse at all.
            is SceneStatus, is SceneRegisterStatus,
            is SensorStatus, is SensorDescriptorStatus, is SensorCadenceStatus, is SensorSettingsStatus,
            is SensorSettingStatus, is SensorColumnStatus, is SensorSeriesStatus,
            is KiplSigStatusMessage -> {
                val status = meshMessage as ApplicationStatusMessage
                val parameters: ByteArray = status.parameters ?: ByteArray(0)
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onSigModelStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "opcode" to meshMessage.opCode,
                            "parameters" to parameters
                    ))
                }
            }
            is ConfigModelPublicationStatus -> {
                Log.d(tag, "received a ConfigModelPublicationStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigModelPublicationStatus",
                            "elementAddress" to meshMessage.elementAddress,
                            "publishAddress" to meshMessage.publishAddress,
                            "appKeyIndex" to meshMessage.appKeyIndex,
                            "credentialFlag" to meshMessage.credentialFlag,
                            "publishTtl" to meshMessage.publishTtl,
                            "publicationSteps" to meshMessage.publicationSteps,
                            "publicationResolution" to meshMessage.publicationResolution,
                            "retransmitCount" to meshMessage.publishRetransmitCount,
                            "retransmitIntervalSteps" to meshMessage.publishRetransmitIntervalSteps,
                            "modelIdentifier" to meshMessage.modelIdentifier,
                            "isSuccessful" to meshMessage.isSuccessful,
                            // KIPL 0.13.0+kipl1 (C-11)
                            "source" to meshMessage.src,
                            "statusCode" to meshMessage.statusCode
                    ))
                }
            }
            is LightLightnessStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onLightLightnessStatus",
                            "presentLightness" to meshMessage.presentLightness,
                            "targetLightness" to meshMessage.targetLightness,
                            "transitionSteps" to meshMessage.transitionSteps,
                            "transitionResolution" to meshMessage.transitionResolution,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is LightCtlStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onLightCtlStatus",
                            "presentLightness" to meshMessage.presentLightness,
                            "targetLightness" to meshMessage.targetLightness,
                            "presentTemperature" to meshMessage.presentTemperature,
                            "targetTemperature" to meshMessage.targetTemperature,
                            "transitionSteps" to meshMessage.transitionSteps,
                            "transitionResolution" to meshMessage.transitionResolution,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is LightHslStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onLightHslStatus",
                            "presentLightness" to meshMessage.presentLightness,
                            "presentHue" to meshMessage.presentHue,
                            "presentSaturation" to meshMessage.presentSaturation,
                            "transitionSteps" to meshMessage.transitionSteps,
                            "transitionResolution" to meshMessage.transitionResolution,
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst
                    ))
                }
            }
            is ConfigNodeResetStatus -> {
                Log.d(tag, "received a ConfigNodeResetStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigNodeResetStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "success" to true
                    ))
                }
            }
            is ConfigNetworkTransmitStatus -> {
                Log.d(tag, "received a ConfigNetworkTransmitStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigNetworkTransmitStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "transmitCount" to meshMessage.networkTransmitCount,
                            "transmitIntervalSteps" to meshMessage.networkTransmitIntervalSteps
                    ))
                }
            }
            is ConfigDefaultTtlStatus -> {
                Log.d(tag, "received a ConfigDefaultTtlStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigDefaultTtlStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "ttl" to meshMessage.ttl
                    ))
                }
            }
            is ConfigKeyRefreshPhaseStatus -> {
                Log.d(tag, "received a ConfigKeyRefreshPhaseStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigKeyRefreshPhaseStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "statusCode" to meshMessage.statusCode,
                            "statusCodeName" to meshMessage.statusCodeName,
                            "netKeyIndex" to meshMessage.netKeyIndex,
                            "transition" to meshMessage.transition
                    ))
                }
            }
            is ConfigBeaconStatus -> {
                Log.d(tag, "received a ConfigBeaconStatus")
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onConfigBeaconStatus",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "enable" to meshMessage.isEnable()
                    ))
                }
            }
            // KIPL 0.13.0+kipl1 (C-11): the library parses a vendor reply as VendorModelMessageStatus only
            // while the last message it sent to that node was a vendor message
            // (DefaultNoOperationMessageState.java, access opcode length 3)
            is VendorModelMessageStatus -> {
                Handler(Looper.getMainLooper()).post {
                    eventSink?.success(mapOf(
                            "eventName" to "onVendorModelMessage",
                            "source" to meshMessage.src,
                            "destination" to meshMessage.dst,
                            "accessPayload" to meshMessage.accessPayload   // 3-byte opcode + parameters
                    ))
                }
            }
            else -> {
                Log.d(tag, "Unknown message received :" + meshMessage.javaClass.toString())
            }
        }
    }

    override fun onUnknownPduReceived(src: Int, accessPayload: ByteArray?) {
        // KIPL 0.13.0+kipl1 (C-11): unsolicited vendor messages (DP STATUS publications) and vendor replies
        // that arrive after another message to the same node land here (DefaultNoOperationMessageState.java
        // handleUnknownPdu). A vendor access opcode is 3 bytes with the two top bits of the first byte set.
        if (accessPayload != null && accessPayload.size >= 3 && (accessPayload[0].toInt() and 0xC0) == 0xC0) {
            Handler(Looper.getMainLooper()).post {
                eventSink?.success(mapOf(
                        "eventName" to "onVendorModelMessage",
                        "source" to src,
                        "destination" to -1,                       // not known on this path
                        "accessPayload" to accessPayload
                ))
            }
        } else {
            Log.d(tag, "onUnknownPduReceived")
        }
    }

    override fun onTransactionFailed(dst: Int, hasIncompleteTimerExpired: Boolean) {
        Log.d(tag, "onTransactionFailed")
    }

    override fun onBlockAcknowledgementProcessed(dst: Int, message: ControlMessage) {
        Log.d(tag, "onBlockAcknowledgementProcessed")
    }

    override fun onBlockAcknowledgementReceived(src: Int, message: ControlMessage) {
        Log.d(tag, "onBlockAcknowledgementReceived")
    }

    override fun onMessageDecryptionFailed(meshLayer: String?, errorMessage: String?) {
        Log.d(tag, "onMessageDecryptionFailed")
    }
}