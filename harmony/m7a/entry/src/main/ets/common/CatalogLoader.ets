import fs from '@ohos.file.fs';
import {
  ALL_INSTANCE_TYPES,
  CatalogItem,
  GameCatalog,
  instanceTypeName
} from '../model/TaskModels';
import { M7ACatalogRawItem, M7AControlCatalogResult } from './ControlClient';

export function catalogFromApiResult(res: M7AControlCatalogResult): GameCatalog {
  const catalog = new GameCatalog();
  if (res.instances !== undefined && res.instances !== null) {
    for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
      const t = ALL_INSTANCE_TYPES[i];
      const tn = instanceTypeName(t);
      const rawList = res.instances[tn];
      const items: CatalogItem[] = [];
      if (Array.isArray(rawList)) {
        for (let j = 0; j < rawList.length; j++) {
          const item: M7ACatalogRawItem = rawList[j];
          if (item.id !== undefined && item.id.length > 0 && item.id !== '无') {
            items.push(new CatalogItem(
              item.id,
              item.title !== undefined && item.title.length > 0 ? item.title : item.id,
              item.detail !== undefined && item.detail !== null ? item.detail : '',
              item.enabled !== false
            ));
          }
        }
      }
      catalog.instances.set(t, items);
    }
  }
  if (Array.isArray(res.characters)) {
    const chars: CatalogItem[] = [];
    for (let i = 0; i < res.characters.length; i++) {
      const item: M7ACatalogRawItem = res.characters[i];
      if (item.id !== undefined && item.id.length > 0) {
        chars.push(new CatalogItem(
          item.id,
          item.title !== undefined && item.title.length > 0 ? item.title : item.id,
          item.detail !== undefined && item.detail !== null ? item.detail : '',
          item.enabled !== false
        ));
      }
    }
    catalog.characters = chars;
  }
  return catalog;
}

export function loadCatalogFromFilesDir(filesDir: string): GameCatalog {
  const catalog = new GameCatalog();
  if (filesDir.length === 0) {
    return catalog;
  }
  const base = filesDir + '/python/app/repo/assets/config/';
  try {
    const instPath = base + 'instance_names.json';
    if (fs.accessSync(instPath)) {
      const text = fs.readTextSync(instPath);
      const parsed = JSON.parse(text) as Record<string, Record<string, string>>;
      for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
        const t = ALL_INSTANCE_TYPES[i];
        const tn = instanceTypeName(t);
        const mapping = parsed[tn];
        const items: CatalogItem[] = [];
        if (mapping !== undefined && mapping !== null && typeof mapping === 'object') {
          const keys = Object.keys(mapping);
          for (let j = 0; j < keys.length; j++) {
            const k = keys[j];
            if (k !== '无' && k.length > 0) {
              const v = mapping[k];
              items.push(new CatalogItem(k, k, typeof v === 'string' ? v : '', true));
            }
          }
        }
        catalog.instances.set(t, items);
      }
    }
  } catch (err) {
    // ignore; API fetch will fill it
  }
  try {
    const charPath = base + 'character_names.json';
    if (fs.accessSync(charPath)) {
      const text = fs.readTextSync(charPath);
      const parsed = JSON.parse(text) as Record<string, string>;
      const keys = Object.keys(parsed);
      const chars: CatalogItem[] = [];
      for (let i = 0; i < keys.length; i++) {
        const k = keys[i];
        const v = parsed[k];
        if (k.length > 0 && typeof v === 'string' && v.length > 0) {
          chars.push(new CatalogItem(k, v, '', true));
        }
      }
      catalog.characters = chars;
    }
  } catch (err) {
    // ignore
  }
  return catalog;
}

export function resolveAvatarUri(filesDir: string, characterKey: string): string {
  if (filesDir.length === 0 || characterKey.length === 0) {
    return '';
  }
  const path = filesDir + '/python/app/repo/assets/images/share/character/' + characterKey + '.png';
  try {
    if (fs.accessSync(path)) {
      return 'file://' + path;
    }
  } catch (err) {
    // missing avatar
  }
  return '';
}
