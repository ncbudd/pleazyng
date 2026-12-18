import React, {useRef, useState} from 'react';
import {Pressable, StyleSheet, Text, View} from 'react-native';
import {
  ProductType,
  PurchaseUpdatesResponseCode,
  PurchasingService,
} from '@amazon-devices/keplerscript-appstore-iap-lib';

const lifetimeSku = 'pleazyng_lifetime_unlock';

export function StoreSupport() {
  const pending = useRef(false);
  const [focused, setFocused] = useState(false);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState('');

  async function checkPurchase() {
    if (pending.current) return;
    pending.current = true;
    setBusy(true);
    setStatus('Checking Amazon purchases…');
    try {
      let page = await PurchasingService.getPurchaseUpdates({reset: true});
      for (let count = 0; count < 20; count++) {
        if (page.responseCode !== PurchaseUpdatesResponseCode.SUCCESSFUL) break;
        const owned = page.receiptList.some(receipt =>
          receipt.sku === lifetimeSku &&
          receipt.productType === ProductType.ENTITLED &&
          !receipt.isCancelled &&
          receipt.cancelDate == null,
        );
        if (owned || !page.hasMore) {
          setStatus(owned ? 'Amazon lifetime purchase found.' : 'No active Amazon lifetime purchase found.');
          return;
        }
        if (count < 19) page = await PurchasingService.getPurchaseUpdates({reset: false});
      }
      setStatus('Amazon purchases could not be checked. Try again.');
    } catch {
      setStatus('Amazon purchases could not be checked. Try again.');
    } finally {
      pending.current = false;
      setBusy(false);
    }
  }

  return (
    <View style={styles.row}>
      <Pressable
        accessibilityRole="button"
        disabled={busy}
        onPress={checkPurchase}
        onFocus={() => setFocused(true)}
        onBlur={() => setFocused(false)}
        style={[styles.button, focused && styles.focused]}>
        <Text style={styles.text}>Check Amazon lifetime purchase</Text>
      </Pressable>
      <Text accessibilityLiveRegion="polite" style={styles.text}>{status}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  row: {flexDirection: 'row', alignItems: 'center', gap: 16, padding: 8},
  button: {padding: 8, borderWidth: 2, borderColor: 'transparent', backgroundColor: '#263449'},
  focused: {borderColor: '#7cceff'},
  text: {color: '#f2f5fa', fontSize: 18},
});
