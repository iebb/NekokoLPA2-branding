import 'package:flutter/widgets.dart';
import 'package:nlpa2/adapter/euicc_adapter.dart';

import 'adapter.dart';
import 'settings.dart';
import 'store.dart';

BaseAdapter createAdapter() => VEuiccAdapter(VirtualCardStore());

Widget settings(BaseAdapter adapter) =>
    VirtualCardsPage(adapter: adapter as VEuiccAdapter);
