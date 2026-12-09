import 'package:get/get.dart';

import '../controller/club_link_controller.dart';
import '../controller/contact_intake_controller.dart';
import '../controller/contact_leak_controller.dart';
import '../controller/contract_proof_controller.dart';
import '../controller/event_controller.dart';
import '../controller/managed_player_declaration_controller.dart';
import '../controller/messaging_config_controller.dart';
import '../controller/offre_controller.dart';
import '../controller/video_controller.dart';

class AdminDashboardBinding extends Bindings {
  @override
  void dependencies() {
    _registerRouteScoped<VideoController>(() => VideoController());
    _registerRouteScoped<OffreController>(() => OffreController());
    _registerRouteScoped<EventController>(() => EventController());
    _registerRouteScoped<ContactIntakeController>(
      () => ContactIntakeController(),
    );
    _registerRouteScoped<ContractProofController>(
      () => ContractProofController(),
    );
    _registerRouteScoped<ClubLinkController>(() => ClubLinkController());
    _registerRouteScoped<ManagedPlayerDeclarationController>(
      () => ManagedPlayerDeclarationController(),
    );
    _registerRouteScoped<ContactLeakController>(() => ContactLeakController());
    _registerRouteScoped<MessagingConfigController>(
      () => MessagingConfigController(),
    );
  }

  void _registerRouteScoped<T>(T Function() builder) {
    if (Get.isRegistered<T>() || Get.isPrepared<T>()) {
      return;
    }

    Get.lazyPut<T>(builder);
  }
}
