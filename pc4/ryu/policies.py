
import json

from ryu.base import app_manager
from ryu.controller import ofp_event
from ryu.controller.handler import (
    CONFIG_DISPATCHER,
    MAIN_DISPATCHER,
    DEAD_DISPATCHER,
    set_ev_cls
)
from ryu.ofproto import ofproto_v1_3



from webob import Response

from ryu.app.wsgi import (
    ControllerBase,
    route,
    WSGIApplication
)


# ============================================================
# CONFIGURATION
# ============================================================

POLICY_COOKIE = 0x454C460000000001

URLLC_NETWORK = "10.45.2.0/24"
EMBB_NETWORK = "10.45.1.0/24"

URLLC_DSCP = 46
EMBB_DSCP = 8

URLLC_PRIORITY = 200
EMBB_PRIORITY = 100


# ============================================================
# REST API CONTROLLER
# ============================================================

class PolicyController(ControllerBase):

    def __init__(self, req, link, data, **config):

        super(PolicyController, self).__init__(
            req, link, data, **config
        )

        self.policy_app = data["policy_app"]

    @route("elf_policy", "/status", methods=["GET"])
    def get_status(self, req, **kwargs):

        result = self.policy_app.get_status()

        return Response(
            content_type="application/json",
            charset="utf-8",
            body=json.dumps(result)
        )

    @route("elf_policy", "/priority", methods=["POST"])
    def activate_priority(self, req, **kwargs):

        success = self.policy_app.activate_priority()

        if not success:

            return Response(
                status=503,
                content_type="application/json",
            charset="utf-8",
                body=json.dumps({
                    "error": "No OpenFlow switch connected"
                })
            )

        return Response(
            content_type="application/json",
            charset="utf-8",
            body=json.dumps({
                "priority_active": True,
                "message": "Priority rules sent to connected switches"
            })
        )

    @route("elf_policy", "/priority", methods=["DELETE"])
    def deactivate_priority(self, req, **kwargs):

        self.policy_app.deactivate_priority()

        return Response(
            content_type="application/json",
            charset="utf-8",
            body=json.dumps({
                "priority_active": False,
                "message": "Priority rules deleted"
            })
        )


# ============================================================
# RYU OPENFLOW APPLICATION
# ============================================================

class ELFPolicyApp(app_manager.RyuApp):

    OFP_VERSIONS = [ofproto_v1_3.OFP_VERSION]

    _CONTEXTS = {
        "wsgi": WSGIApplication
    }

    def __init__(self, *args, **kwargs):

        super(ELFPolicyApp, self).__init__(*args, **kwargs)

        self.datapaths = {}

        self.priority_active = False

        # Register REST controller
        wsgi = kwargs["wsgi"]

        wsgi.register(
            PolicyController,
            {
                "policy_app": self
            }
        )

        self.logger.info("ELF Ryu controller initialized")

    # --------------------------------------------------------
    # SWITCH DISCOVERY
    # --------------------------------------------------------

    @set_ev_cls(
        ofp_event.EventOFPSwitchFeatures,
        CONFIG_DISPATCHER
    )
    def switch_features_handler(self, ev):

        datapath = ev.msg.datapath

        self.datapaths[datapath.id] = datapath

        self.logger.info(
            "Switch connected: dpid=%016x",
            datapath.id
        )

        # Reapply policies if a switch reconnects
        if self.priority_active:

            self.install_policy(datapath)

    @set_ev_cls(
        ofp_event.EventOFPStateChange,
        [MAIN_DISPATCHER, DEAD_DISPATCHER]
    )
    def state_change_handler(self, ev):

        datapath = ev.datapath

        if ev.state == MAIN_DISPATCHER:

            self.datapaths[datapath.id] = datapath

        elif ev.state == DEAD_DISPATCHER:

            self.datapaths.pop(datapath.id, None)

            self.logger.info(
                "Switch disconnected: dpid=%016x",
                datapath.id
            )

    # --------------------------------------------------------
    # INSTALL OPENFLOW PRIORITY RULES
    # --------------------------------------------------------

    def install_policy(self, datapath):

        ofp = datapath.ofproto
        parser = datapath.ofproto_parser

        rules = [
            (
                URLLC_NETWORK,
                URLLC_DSCP,
                URLLC_PRIORITY
            ),
            (
                EMBB_NETWORK,
                EMBB_DSCP,
                EMBB_PRIORITY
            )
        ]

        for source, dscp, priority in rules:

            match = parser.OFPMatch(
                eth_type=0x0800,
                ipv4_src=source
            )

            actions = [

                parser.OFPActionSetField(
                    ip_dscp=dscp
                ),

                parser.OFPActionOutput(
                    ofp.OFPP_NORMAL,
                    0
                )

            ]

            instructions = [

                parser.OFPInstructionActions(
                    ofp.OFPIT_APPLY_ACTIONS,
                    actions
                )

            ]

            mod = parser.OFPFlowMod(
                datapath=datapath,
                cookie=POLICY_COOKIE,
                table_id=0,
                command=ofp.OFPFC_ADD,
                priority=priority,
                buffer_id=ofp.OFP_NO_BUFFER,
                out_port=ofp.OFPP_ANY,
                out_group=ofp.OFPG_ANY,
                match=match,
                instructions=instructions
            )

            datapath.send_msg(mod)

            self.logger.info(
                "Installed rule: source=%s DSCP=%d priority=%d",
                source,
                dscp,
                priority
            )

    # --------------------------------------------------------
    # ACTIVATE PRIORITY
    # --------------------------------------------------------

    def activate_priority(self):

        if not self.datapaths:

            self.logger.warning(
                "Cannot activate: no switch connected"
            )

            return False

        for datapath in list(self.datapaths.values()):

            try:

                self.install_policy(datapath)

            except Exception:

                self.logger.exception(
                    "Failed to send policy to switch %s",
                    datapath.id
                )

                return False

        self.priority_active = True

        return True

    # --------------------------------------------------------
    # DELETE ONLY OUR OWN RULES
    # --------------------------------------------------------

    def deactivate_priority(self):

        for datapath in list(self.datapaths.values()):

            ofp = datapath.ofproto
            parser = datapath.ofproto_parser

            mod = parser.OFPFlowMod(
                datapath=datapath,
                cookie=POLICY_COOKIE,
                cookie_mask=0xFFFFFFFFFFFFFFFF,
                table_id=0,
                command=ofp.OFPFC_DELETE,
                out_port=ofp.OFPP_ANY,
                out_group=ofp.OFPG_ANY,
                match=parser.OFPMatch()
            )

            datapath.send_msg(mod)

        self.priority_active = False

        self.logger.info("ELF priority rules deactivated")

        return True

    # --------------------------------------------------------
    # CONTROLLER STATUS
    # --------------------------------------------------------

    def get_status(self):

        switches = [

            {
                "dpid": "0x%016x" % datapath.id,
                "protocol": "OpenFlow 1.3"
            }

            for datapath in self.datapaths.values()

        ]

        return {

            "controller": "running",

            "connected_switches": switches,

            "priority_active": self.priority_active

        }

