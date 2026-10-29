<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import CatalogProductsAPI from 'dashboard/api/catalog/products';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// A variant can show its own picture (the blue shirt) instead of the product images.
const props = defineProps({
  productId: { type: String, required: true },
  variantId: { type: Number, required: true },
});

const imageUrl = defineModel({ type: String, default: null });
const { t } = useI18n();
const fileInputRef = ref(null);

const upload = async event => {
  const [file] = event.target.files || [];
  if (!file) return;
  try {
    const { data } = await CatalogProductsAPI.attachVariantImage(
      props.productId,
      props.variantId,
      file
    );
    imageUrl.value = data.variants.find(
      variant => variant.id === props.variantId
    )?.image_url;
  } catch (error) {
    useAlert(parseAPIErrorResponse(error) || t('CATALOG.COMMON.ERROR'));
  } finally {
    event.target.value = '';
  }
};

const remove = async () => {
  try {
    await CatalogProductsAPI.deleteVariantImage(
      props.productId,
      props.variantId
    );
    imageUrl.value = null;
  } catch (error) {
    useAlert(t('CATALOG.COMMON.ERROR'));
  }
};
</script>

<template>
  <div class="relative group shrink-0">
    <button
      type="button"
      class="flex items-center justify-center overflow-hidden rounded-md size-10 bg-n-alpha-2"
      :aria-label="t('CATALOG.PRODUCT_FORM.UPLOAD_VARIANT_IMAGE')"
      @click="fileInputRef.click()"
    >
      <img
        v-if="imageUrl"
        :src="imageUrl"
        :alt="t('CATALOG.PRODUCT_FORM.VARIANT_IMAGE')"
        class="object-cover size-full"
      />
      <Icon v-else icon="i-lucide-image-plus" class="size-4 text-n-slate-10" />
    </button>
    <Button
      v-if="imageUrl"
      icon="i-lucide-x"
      color="ruby"
      size="xs"
      class="absolute hidden -top-2 -end-2 group-hover:flex"
      :aria-label="t('CATALOG.PRODUCT_FORM.REMOVE_VARIANT_IMAGE')"
      @click="remove"
    />
    <input
      ref="fileInputRef"
      type="file"
      accept="image/jpeg,image/png,image/webp"
      class="hidden"
      @change="upload"
    />
  </div>
</template>
