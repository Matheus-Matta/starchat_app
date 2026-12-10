<script setup>
import { ref } from 'vue';

const props = defineProps({
  title: { type: String, required: true },
  description: { type: String, default: '' },
  collapsible: { type: Boolean, default: false },
});

const isOpen = ref(true);

const toggle = () => {
  if (props.collapsible) isOpen.value = !isOpen.value;
};
</script>

<template>
  <section
    class="overflow-hidden border rounded-lg shadow-sm border-n-weak bg-n-solid-1"
  >
    <header
      class="flex items-center justify-between gap-3 px-4 min-h-[2.625rem] bg-n-alpha-1"
      :class="{ 'border-b border-n-weak': isOpen }"
    >
      <component
        :is="collapsible ? 'button' : 'h3'"
        :type="collapsible ? 'button' : undefined"
        class="flex items-center flex-1 gap-2 py-2 text-label text-n-slate-12 text-start"
        :aria-expanded="collapsible ? isOpen : undefined"
        @click="toggle"
      >
        {{ title }}
        <span
          v-if="collapsible"
          class="i-lucide-chevron-down size-4 text-n-slate-10 transition-transform ms-auto"
          :class="{ '-rotate-90': !isOpen }"
        />
      </component>
      <div v-if="$slots.actions && isOpen" class="flex items-center gap-2">
        <slot name="actions" />
      </div>
    </header>
    <div v-show="isOpen" class="flex flex-col gap-4 p-4">
      <p v-if="description" class="!m-0 text-body-main text-n-slate-11">
        {{ description }}
      </p>
      <slot />
    </div>
  </section>
</template>
