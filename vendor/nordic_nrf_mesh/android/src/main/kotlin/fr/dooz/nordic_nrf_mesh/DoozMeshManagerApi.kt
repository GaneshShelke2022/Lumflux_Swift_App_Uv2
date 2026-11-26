package fr.dooz.nordic_nrf_mesh

import android.content.Context
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.EventChannel.EventSink
import io.flutter.plugin.common.EventChannel.StreamHandler
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import no.nordicsemi.android.mesh.MeshManagerApi
import no.nordicsemi.android.mesh.MeshNetwork
import no.nordicsemi.android.mesh.transport.*
import java.util.*
import kotlin.collections.ArrayList


class DoozMeshManagerApi(context: Context, binaryMessenger: BinaryMessenger) : StreamHandler, MethodChannel.MethodCallHandler {
    private var mMeshManagerApi: MeshManagerApi = MeshManagerApi(context.applicationContext)
    private var eventSink: EventSink? = null
    private var doozMeshNetwork: DoozMeshNetwork? = null
    private val doozMeshManagerCallbacks: DoozMeshManagerCallbacks
    private val doozMeshProvisioningStatusCallbacks: DoozMeshProvisioningStatusCallbacks
    private var doozMeshStatusCallbacks: DoozMeshStatusCallbacks
    private val unProvisionedMeshNodes: ArrayList<DoozUnprovisionedMeshNode> = ArrayList()
    var currentProvisionedMeshNode: DoozProvisionedMeshNode? = null
    private val tag: String = DoozMeshManagerApi::class.java.simpleName

    init {
        EventChannel(binaryMessenger, "$namespace/mesh_manager_api/events").setStreamHandler(this)
        MethodChannel(binaryMessenger, "$namespace/mesh_manager_api/methods").setMethodCallHandler(this)

        doozMeshManagerCallbacks = DoozMeshManagerCallbacks(binaryMessenger, eventSink)
        doozMeshProvisioningStatusCallbacks = DoozMeshProvisioningStatusCallbacks(binaryMessenger, eventSink, unProvisionedMeshNodes, this)
        doozMeshStatusCallbacks = DoozMeshStatusCallbacks(eventSink)

        mMeshManagerApi.setMeshManagerCallbacks(doozMeshManagerCallbacks)
        mMeshManagerApi.setProvisioningStatusCallbacks(doozMeshProvisioningStatusCallbacks)
        mMeshManagerApi.setMeshStatusCallbacks(doozMeshStatusCallbacks)
    }

    private fun loadMeshNetwork() {
        mMeshManagerApi.loadMeshNetwork()
    }

    private fun handleNotifications(mtu: Int, pdu: ByteArray) {
        mMeshManagerApi.handleNotifications(mtu, pdu)
    }

    private fun handleWriteCallbacks(mtu: Int, pdu: ByteArray) {
        mMeshManagerApi.handleWriteCallbacks(mtu, pdu)
    }

    private fun importMeshNetworkJson(json: String) {
        mMeshManagerApi.importMeshNetworkJson(json)
    }

    private fun exportMeshNetwork(): String? {
        return mMeshManagerApi.exportMeshNetwork()
    }

    private fun deleteMeshNetworkFromDb(meshNetworkId: String) {
        if (mMeshManagerApi.meshNetwork?.meshUUID == meshNetworkId) {
            val meshNetwork: MeshNetwork = doozMeshNetwork!!.meshNetwork
            mMeshManagerApi.deleteMeshNetworkFromDb(meshNetwork)
        }
    }

    override fun onListen(arguments: Any?, events: EventSink?) {
        Log.d(tag, "onListen $arguments $events")
        this.eventSink = events
        doozMeshManagerCallbacks.eventSink = eventSink
        doozMeshProvisioningStatusCallbacks.eventSink = eventSink
        doozMeshStatusCallbacks.eventSink = eventSink
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        doozMeshManagerCallbacks.eventSink = null
        doozMeshProvisioningStatusCallbacks.eventSink = null
        doozMeshStatusCallbacks.eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadMeshNetwork" -> {
                loadMeshNetwork()
                result.success(null)
            }
            "importMeshNetworkJson" -> {
                importMeshNetworkJson(call.argument<String>("json")!!)
                result.success(null)
            }
            "deleteMeshNetworkFromDb" -> {
                deleteMeshNetworkFromDb(call.argument<String>("id")!!)
                result.success(null)
            }
            "exportMeshNetwork" -> {
                val json = exportMeshNetwork()
                result.success(json)
            }
            "resetMeshNetwork" -> {
                mMeshManagerApi.resetMeshNetwork()
                result.success(null)
            }
            "identifyNode" -> {
                mMeshManagerApi.identifyNode(UUID.fromString(call.argument<String>("serviceUuid")!!))
                result.success(null)
            }
            "getSequenceNumberForAddress" -> {
                val address = call.argument<Int>("address")!!
                val pNode = mMeshManagerApi.meshNetwork!!.getNode(address)
                result.success(pNode.sequenceNumber)
            }
            "setSequenceNumberForAddress" -> {
                val address = call.argument<Int>("address")!!
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val pNode: ProvisionedMeshNode = currentMeshNetwork.getNode(address)
                pNode.sequenceNumber = sequenceNumber
                result.success(null)
            }
            "sendConfigModelAppBind" -> {
                val nodeId = call.argument<Int>("nodeId")!!
                val elementId = call.argument<Int>("elementId")!!
                val modelId = call.argument<Int>("modelId")!!
                val appKeyIndex = call.argument<Int>("appKeyIndex")!!
                val configModelAppBind = ConfigModelAppBind(elementId, modelId, appKeyIndex)
                mMeshManagerApi.createMeshPdu(nodeId, configModelAppBind)
                result.success(null)
            }
            "sendGenericLevelSet" -> {
                val sequenceNumber = getSequenceNumber(mMeshManagerApi.meshNetwork)
                val address = call.argument<Int>("address")!!
                val level = call.argument<Int>("level")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val transitionStep = call.argument<Int>("transitionStep")
                val transitionResolution = call.argument<Int>("transitionResolution")
                val delay = call.argument<Int>("delay")
                val meshMessage: MeshMessage = GenericLevelSet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        transitionStep,
                        transitionResolution,
                        delay,
                        level,
                        sequenceNumber
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendGenericLevelGet" -> {
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val meshMessage: MeshMessage = GenericLevelGet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex)
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendGenericOnOffSet" -> {
                val address = call.argument<Int>("address")!!
                val value = call.argument<Boolean>("value")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val transitionStep = call.argument<Int>("transitionStep")
                val transitionResolution = call.argument<Int>("transitionResolution")
                val delay = call.argument<Int>("delay")
                val meshMessage: MeshMessage = GenericOnOffSet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        value,
                        sequenceNumber,
                        transitionStep,
                        transitionResolution,
                        delay
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendGenericOnOffSetUnacknowledged" -> {
                val address = call.argument<Int>("address")!!
                val value = call.argument<Boolean>("value")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val transitionStep = call.argument<Int>("transitionStep") ?: 0
                val transitionResolution = call.argument<Int>("transitionResolution") ?: 0
                val delay = call.argument<Int>("delay") ?: 0
                val meshMessage: MeshMessage = GenericOnOffSetUnacknowledged(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        value,
                        sequenceNumber,
                        transitionStep,
                        transitionResolution,
                        delay
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendGenericOnOffGet" -> {
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val meshMessage: MeshMessage = GenericOnOffGet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex)
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "getSNBeacon" -> {
                val address = call.argument<Int>("address")!!
                val meshMessage: MeshMessage = ConfigBeaconGet()
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "setSNBeacon" -> {
                val address = call.argument<Int>("address")!!
                val enable = call.argument<Boolean>("enable")!!
                val meshMessage: MeshMessage = ConfigBeaconSet(enable)
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "setNetworkTransmitSettings" -> {
                val address = call.argument<Int>("address")!!
                val transmitCount = call.argument<Int>("transmitCount")!!
                val transmitIntervalSteps = call.argument<Int>("transmitIntervalSteps")!!
                val meshMessage: MeshMessage = ConfigNetworkTransmitSet(
                    transmitCount,
                    transmitIntervalSteps
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "getNetworkTransmitSettings" -> {
                val address = call.argument<Int>("address")!!
                val meshMessage: MeshMessage = ConfigNetworkTransmitGet()
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "getDefaultTtl" -> {
                val address = call.argument<Int>("address")!!
                val meshMessage: MeshMessage = ConfigDefaultTtlGet()
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "setDefaultTtl" -> {
                val address = call.argument<Int>("address")!!
                val ttl = call.argument<Int>("ttl")!!
                val meshMessage: MeshMessage = ConfigDefaultTtlSet(ttl)
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "keyRefreshPhaseGet" -> {
                val address = call.argument<Int>("address")!!
                val netKeyIndex = call.argument<Int>("netKeyIndex")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val meshMessage: MeshMessage = ConfigKeyRefreshPhaseGet(currentMeshNetwork.netKeys[netKeyIndex])
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "keyRefreshPhaseSet" -> {
                val address = call.argument<Int>("address")!!
                val netKeyIndex = call.argument<Int>("netKeyIndex")!!
                val transition = call.argument<Int>("transition")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val meshMessage: MeshMessage = ConfigKeyRefreshPhaseSet(currentMeshNetwork.netKeys[netKeyIndex], transition)
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendConfigModelSubscriptionAdd" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val subscriptionAddress = call.argument<Int>("subscriptionAddress")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                // KIPL 0.13.0+kipl2: an element of no known node answered with a NullPointerException
                val pNode: ProvisionedMeshNode? = currentMeshNetwork.getNode(elementAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "no node owns element $elementAddress", null)
                    return
                }
                val meshMessage = ConfigModelSubscriptionAdd(elementAddress, subscriptionAddress, modelIdentifier)
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            "sendConfigModelSubscriptionDelete" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val subscriptionAddress = call.argument<Int>("subscriptionAddress")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                // KIPL 0.13.0+kipl4 (Lumflux 1.4.0, the room link): as the Add - an element of no known node answered
                // with a NullPointerException. A vendor model id (0x02E50001) goes as 4 octets
                // (ConfigModelSubscriptionDelete.assembleMessageParameters), its 9-octet status is parsed by the library.
                val pNode: ProvisionedMeshNode? = currentMeshNetwork.getNode(elementAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "no node owns element $elementAddress", null)
                    return
                }
                val meshMessage = ConfigModelSubscriptionDelete(elementAddress, subscriptionAddress, modelIdentifier)
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            // KIPL 0.13.0+kipl4 (Lumflux 1.4.0, independent review L-2): the room link SETS the vendor DP model's list
            // to the room group - the firmware takes the first group of that list. The library's
            // ConfigModelSubscriptionOverwrite writes a vendor model id as 4 octets; DefaultNoOperationMessageState
            // files the status as an overwrite in the node (it replaces the list).
            "sendConfigModelSubscriptionOverwrite" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val subscriptionAddress = call.argument<Int>("subscriptionAddress")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val pNode: ProvisionedMeshNode? = currentMeshNetwork.getNode(elementAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "no node owns element $elementAddress", null)
                    return
                }
                val meshMessage = ConfigModelSubscriptionOverwrite(elementAddress, subscriptionAddress, modelIdentifier)
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            "sendConfigModelSubscriptionDeleteAll" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                // KIPL 0.13.0+kipl4 (Lumflux 1.4.0, independent review L-2): as the Add / Delete - to the node that owns
                // the element (DooZ sent it to the element address itself: right for element 0 only), NOT_FOUND for
                // an element of no known node. The status carries the unassigned address 0x0000.
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val pNode: ProvisionedMeshNode? = currentMeshNetwork.getNode(elementAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "no node owns element $elementAddress", null)
                    return
                }
                val meshMessage = ConfigModelSubscriptionDeleteAll(elementAddress, modelIdentifier)
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            "sendConfigModelPublicationSet" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val publishAddress = call.argument<Int>("publishAddress")!!
                val appKeyIndex = call.argument<Int>("appKeyIndex")!!
                val credentialFlag = call.argument<Boolean>("credentialFlag")!!
                val publishTtl = call.argument<Int>("publishTtl")!!
                val publicationSteps = call.argument<Int>("publicationSteps")!!
                val publicationResolution = call.argument<Int>("publicationResolution")!!
                val retransmitCount = call.argument<Int>("retransmitCount")!!
                val retransmitIntervalSteps = call.argument<Int>("retransmitIntervalSteps")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                // KIPL 0.13.0+kipl2: an element of no known node answered with a NullPointerException
                val pNode: ProvisionedMeshNode? = currentMeshNetwork.getNode(elementAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "no node owns element $elementAddress", null)
                    return
                }
                val meshMessage = ConfigModelPublicationSet(
                        elementAddress,
                        publishAddress,
                        appKeyIndex,
                        credentialFlag,
                        publishTtl,
                        publicationSteps,
                        publicationResolution,
                        retransmitCount,
                        retransmitIntervalSteps,
                        modelIdentifier
                )
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            "doozScenarioSet" -> {
                val scenarioId = call.argument<Int>("scenarioId")!!
                val command = call.argument<Int>("command")!!
                val io = call.argument<Int>("io")!!
                val isActive = call.argument<Boolean>("isActive")!!
                val unused = call.argument<Int>("unused")!!
                val value = call.argument<Int>("value")!!
                val transition = call.argument<Int>("transition")!!
                val startAt = call.argument<Int>("startAt")!!
                val duration = call.argument<Int>("duration")!!
                val daysInWeek = call.argument<Int>("daysInWeek")!!
                val correlation = call.argument<Int>("correlation")!!
                val extra = call.argument<Int?>("extra")
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = getSequenceNumber(mMeshManagerApi.meshNetwork)
                val meshMessage = DoozScenarioSet(
                    mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                    scenarioId,
                    command,
                    io,
                    isActive,
                    unused,
                    value,
                    transition,
                    startAt,
                    duration,
                    daysInWeek,
                    correlation,
                    extra,
                    sequenceNumber,
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "doozScenarioEpochSet" -> {
                val packed = call.argument<Int>("packed")!!
                val epoch = call.argument<Int>("epoch")!!
                val correlation = call.argument<Int>("correlation")!!
                val extra = call.argument<Int?>("extra")
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = getSequenceNumber(mMeshManagerApi.meshNetwork)
                val meshMessage = DoozEpochSet(
                    mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                    packed,
                    epoch,
                    correlation,
                    extra,
                    sequenceNumber,
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "getPublicationSettings" -> {
                val elementAddress = call.argument<Int>("elementAddress")!!
                val modelIdentifier = call.argument<Int>("modelIdentifier")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val pNode: ProvisionedMeshNode = currentMeshNetwork.getNode(elementAddress)
                val meshMessage = ConfigModelPublicationGet(
                        elementAddress,
                        modelIdentifier
                )
                mMeshManagerApi.createMeshPdu(pNode.unicastAddress, meshMessage)
                result.success(null)
            }
            "sendV2MagicLevel" -> {
                val io = call.argument<Int>("io")!!
                val index = call.argument<Int>("index")!!
                val value = call.argument<Int>("value")!!
                val correlation = call.argument<Int>("correlation")!!
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = getSequenceNumber(mMeshManagerApi.meshNetwork)
                val meshMessage = MagicLevelSet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        io, index, value, correlation, sequenceNumber
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "getV2MagicLevel" -> {
                val io = call.argument<Int>("io")!!
                val index = call.argument<Int>("index")!!
                val correlation = call.argument<Int>("correlation")!!
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val sequenceNumber = getSequenceNumber(mMeshManagerApi.meshNetwork)
                val meshMessage = MagicLevelGet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        io, index, correlation, sequenceNumber
                )
                mMeshManagerApi.createMeshPdu(address, meshMessage)
                result.success(null)
            }
            "sendLightLightness" -> {
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val lightness = call.argument<Int>("lightness")!!
                val lightnessSet = LightLightnessSet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        lightness,
                        sequenceNumber)
                mMeshManagerApi.createMeshPdu(address, lightnessSet)
                result.success(null)
            }
            "sendLightCtl" -> {
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val lightness = call.argument<Int>("lightness")!!
                val temperature = call.argument<Int>("temperature")!!
                val lightDeltaUV = call.argument<Int>("lightDeltaUV")!!
                val lightCtlSet = LightCtlSet(
                        mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        lightness,
                        temperature,
                        lightDeltaUV,
                        sequenceNumber)
                mMeshManagerApi.createMeshPdu(address, lightCtlSet)
                result.success(null)
            }
            "sendLightHsl" -> {
                val sequenceNumber = call.argument<Int>("sequenceNumber")!!
                val address = call.argument<Int>("address")!!
                val keyIndex = call.argument<Int>("keyIndex")!!
                val lightness = call.argument<Int>("lightness")!!
                val hue = call.argument<Int>("hue")!!
                val saturation = call.argument<Int>("saturation")!!
                val lightHslSet = LightHslSet(mMeshManagerApi.meshNetwork!!.getAppKey(keyIndex),
                        lightness, hue, saturation, sequenceNumber)
                mMeshManagerApi.createMeshPdu(address, lightHslSet)
                result.success(null)
            }
            "getDeviceUuid" -> {
                val serviceData = call.argument<ByteArray>("serviceData")!!
                result.success(mMeshManagerApi.getDeviceUuid(serviceData).toString())
            }
            "handleNotifications" -> {
                val pdu = call.argument<ByteArray>("pdu")!!
                handleNotifications(call.argument<Int>("mtu")!!, pdu)
                result.success(null)
            }
            "handleWriteCallbacks" -> {
                val pdu = call.argument<ArrayList<Int>>("pdu")!!
                handleWriteCallbacks(call.argument<Int>("mtu")!!, arrayListToByteArray(pdu))
                result.success(null)
            }
            "cleanProvisioningData" -> {
                unProvisionedMeshNodes.clear()
                currentProvisionedMeshNode = null
                result.success(null)
            }
            "provisioning" -> {
                val uuid = UUID.fromString(call.argument("uuid")!!)
                val unProvisionedMeshNode = unProvisionedMeshNodes.firstOrNull { it.meshNode.deviceUuid == uuid }
                if (unProvisionedMeshNode == null) {
                    result.error("NOT_FOUND", "MeshNode with uuid $uuid doesn't exist", null)
                    return
                }
                mMeshManagerApi.startProvisioning(unProvisionedMeshNode.meshNode)
                result.success(null)
            }
            "cachedProvisionedMeshNodeUuid" -> {
                if (null == currentProvisionedMeshNode) {
                    result.success(null)
                } else {
                    val provisionedMeshNode = currentProvisionedMeshNode!!
                    result.success(provisionedMeshNode.meshNode.getUuid())
                }
            }
            "deprovision" -> {
                // KIPL 0.13.0+kipl1 (V0.6.0, contract C-11): exactly one reply. The DooZ version replied
                // twice (error or false, then true), which Flutter rejects with "Reply already submitted".
                // true = Config Node Reset handed to the library, false = the send failed,
                // error NOT_FOUND = no node with this unicast address in the local network.
                val unicastAddress = call.argument<Int>("unicastAddress")!!
                val pNode: ProvisionedMeshNode? = mMeshManagerApi.meshNetwork?.getNode(unicastAddress)
                if (pNode == null) {
                    result.error("NOT_FOUND", "MeshNode with unicastAddress $unicastAddress doesn't exist", null)
                } else {
                    try {
                        Log.d(tag, "Config Node Reset to $unicastAddress")
                        mMeshManagerApi.createMeshPdu(unicastAddress, ConfigNodeReset())
                        result.success(true)
                    } catch (ex: Exception) {
                        Log.e(tag, ex.message.toString())
                        result.success(false)
                    }
                }
            }
            "sendConfigCompositionDataGet" -> {
                mMeshManagerApi.createMeshPdu(call.argument("dest")!!, ConfigCompositionDataGet())
                result.success(null)
            }
            "sendConfigAppKeyAdd" -> {
                val currentMeshNetwork = mMeshManagerApi.meshNetwork!!
                val configAppKeyAdd = ConfigAppKeyAdd(currentMeshNetwork.netKeys[0], currentMeshNetwork.appKeys[0])
                mMeshManagerApi.createMeshPdu(call.argument("dest")!!, configAppKeyAdd)
                result.success(null)
            }
            "setMtuSize" -> {
                doozMeshManagerCallbacks.mtuSize = call.argument<Int>("mtuSize")!!
                result.success(null)
            }
            "nodeIdentityMatches" -> {
                val serviceData = call.argument<ByteArray>("serviceData")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork
                if (currentMeshNetwork != null && mMeshManagerApi.isAdvertisedWithNodeIdentity(serviceData)) {
                    for (node in currentMeshNetwork.nodes) {
                        if (mMeshManagerApi.nodeIdentityMatches(node, serviceData)) {
                            result.success(true)
                            return
                        }
                    }
                }
                result.success(false)
            }
            "networkIdMatches" -> {
                val serviceData = call.argument<ByteArray>("serviceData")!!
                val currentMeshNetwork = mMeshManagerApi.meshNetwork
                if (currentMeshNetwork != null) {
                    val networkKeys = currentMeshNetwork.netKeys
                    if (networkKeys != null && networkKeys.isNotEmpty()) {
                        val networkId = mMeshManagerApi.generateNetworkId(networkKeys[0].key)
                        val matches = mMeshManagerApi.networkIdMatches(networkId, serviceData)
                        result.success(matches)
                        return
                    }
                }
                result.success(false)
            }
            "isAdvertisingWithNetworkIdentity" -> {
                val serviceData = call.argument<ByteArray>("serviceData")!!
                try {
                    result.success(mMeshManagerApi.isAdvertisingWithNetworkIdentity(serviceData))
                } catch (e: Exception) {
                    result.error("101", e.message, "an error occured while checking service data")
                }
            }
            "isAdvertisedWithNodeIdentity" -> {
                val serviceData = call.argument<ByteArray>("serviceData")!!
                try {
                    result.success(mMeshManagerApi.isAdvertisedWithNodeIdentity(serviceData))
                } catch (e: Exception) {
                    result.error("102", e.message, "an error occured while checking service data")
                }
            }
            // ---- KIPL 0.13.0+kipl1 (V0.6.0, contract C-11): vendor model message, for the KIPL vendor
            // DP model {CID 0x02E5, model 0x0001}. The reply or publication comes back as the event
            // "onVendorModelMessage" (DoozMeshStatusCallbacks), never as the result of this call.
            "sendVendorModelMessage" -> {
                val address = call.argument<Int>("address")!!
                val companyId = call.argument<Int>("companyId")!!
                val modelId = call.argument<Int>("modelId")!!          // 32-bit, (CID shl 16) or model
                val opcode = call.argument<Int>("opcode")!!            // 0xC0..0xFF (the library ORs 0xC0)
                val parameters = byteArrayArgument(call.argument<Any>("parameters"))
                val acknowledged = call.argument<Boolean>("acknowledged") ?: true
                val keyIndex = call.argument<Int>("keyIndex") ?: 0
                val appKey = mMeshManagerApi.meshNetwork?.getAppKey(keyIndex)
                if (appKey == null) {
                    result.error("NO_APP_KEY", "AppKey index $keyIndex is not in the mesh network", null)
                } else {
                    val meshMessage: MeshMessage = if (acknowledged)
                        VendorModelMessageAcked(appKey, modelId, companyId, opcode, parameters)
                    else
                        VendorModelMessageUnacked(appKey, modelId, companyId, opcode, parameters)
                    mMeshManagerApi.createMeshPdu(address, meshMessage)
                    result.success(null)
                }
            }
            // ---- KIPL 0.13.0+kipl2 (Lumflux 1.2.0): any SIG model message with a 1- or 2-octet opcode and
            // parameters built by the app (Scene and Sensor messages, incl. vendor sensor property ids).
            // Statuses come back as the event "onSigModelStatus" (DoozMeshStatusCallbacks).
            "sendSigModelMessage" -> {
                val address = call.argument<Int>("address")!!
                val opcode = call.argument<Int>("opcode")!!
                val parameters = byteArrayArgument(call.argument<Any>("parameters"))
                val keyIndex = call.argument<Int>("keyIndex") ?: 0
                val appKey = mMeshManagerApi.meshNetwork?.getAppKey(keyIndex)
                when {
                    appKey == null ->
                        result.error("NO_APP_KEY", "AppKey index $keyIndex is not in the mesh network", null)
                    !KiplSigModelMessage.isSupportedOpCode(opcode) ->
                        result.error("BAD_OPCODE", "0x${Integer.toHexString(opcode)} is not a 1- or 2-octet SIG opcode", null)
                    else -> {
                        mMeshManagerApi.createMeshPdu(address, KiplSigModelMessage(appKey, opcode, parameters))
                        result.success(null)
                    }
                }
            }
            else -> {
                result.notImplemented()
            }
        }
    }

    // KIPL 0.13.0+kipl1: a Dart Uint8List arrives as ByteArray, a plain List<int> as a list of Int;
    // accept both so a caller that forgets Uint8List.fromList still sends the right bytes.
    private fun byteArrayArgument(value: Any?): ByteArray {
        return when (value) {
            null -> ByteArray(0)
            is ByteArray -> value
            is List<*> -> ByteArray(value.size) { i -> ((value[i] as Number).toInt() and 0xFF).toByte() }
            else -> throw IllegalArgumentException("parameters must be a byte list, got ${value.javaClass.simpleName}")
        }
    }
}

